# SPDX-License-Identifier: MIT OR Apache-2.0
# modules/nixboot-secure.nix -- Secure Boot posture and operator tooling.
#
# Composed into modules/nixboot.nix via `imports` (same `options.nixboot`
# namespace). Owns `secureBoot.*` + `tools.*` and the Secure Boot
# installation wiring: lanzaboote PKI inputs, first-boot key generation,
# the sbctl config, tool exposure, and the enrollment derivation (built by
# lib/mk-enroll-sb.nix, exposed as `system.build.nixbootEnrollSb`).
{
  config,
  options,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nixboot;
  lzbt = import ../lib/lanzaboote-guard.nix { inherit lib options; };
  facts = import ../lib/boot-facts.nix {
    inherit lib cfg;
    nsImages = config.nixstorage.layout.images or { };
    sshPackage = config.programs.ssh.package;
  };
  inherit (facts) sbctlConfWritten;
  enrollSb = import ../lib/mk-enroll-sb.nix {
    inherit pkgs cfg;
    bootInstaller = config.system.build.installBootLoader;
  };
in
{
  options.nixboot = {
    ## ── Secure Boot ─────────────────────────────────────────────────────────
    secureBoot = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Are this host's boot images signed with operator-owned keys and verified by firmware, instead of relying on Microsoft's shipped keys or no verification at all?";
      };

      pkiBundle = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = ''
          Where on this host does the sbctl PKI (the PK/KEK/db key and
          certificate tree) live? Must be on storage that survives a
          tmpfs root. nixboot consumes a PATH and is deliberately
          agnostic about how the bundle got there -- decrypting a sops
          secret or injecting one at image-build time is a secrets/build
          concern, not a boot option.
        '';
      };

      keySource = lib.mkOption {
        type = lib.types.enum [
          "stable"
          "autogenerate"
        ];
        default = "stable";
        description = ''
          Did an operator supply a stable, durable key set (pkiBundle),
          or may this host mint its own the first time it boots?
          Replaces an implicit "is pkiBundle set" inference with a
          decision that is stated, not guessed at. "autogenerate" implies
          the host trusts whatever key it happens to generate first --
          fine for a throwaway or single-purpose box, wrong for anything
          that needs its enrollment to survive a reinstall.
        '';
      };

      opromPolicy = lib.mkOption {
        type = lib.types.enum [
          "tpm-eventlog"
          "microsoft"
          "none"
        ];
        default = "tpm-eventlog";
        description = ''
          Which option-ROM allowance does firmware key enrollment make?
          Passed straight through to `sbctl enroll-keys` as
          `--tpm-eventlog`, `--microsoft`, or no flag at all for "none".
          "none" can leave a board unable to POST if it has an add-in
          card whose option ROM sbctl would otherwise have permitted --
          nixboot deliberately never passes sbctl's own
          `--yes-this-might-brick-my-machine` override to work around
          that; if "none" is genuinely wrong for a board, the fix is to
          pick a different value, not to force through the refusal.
        '';
      };

      enrollTool.enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = ''
          Does this host carry the operator-run firmware enrollment
          command (`nixboot-enroll-sb`)? Deliberately never a systemd
          unit and never wired to run automatically: firmware NVRAM is
          the one piece of state nixboot cannot roll back, so enrollment
          only ever happens because a human, at the machine, ran the
          command while firmware Setup Mode was on.
        '';
      };

      sbctlCompat = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = ''
          Can a bare `sbctl status` / `sbctl verify` run on this box and
          actually find the PKI, rather than reporting "not installed"?
          Writes /etc/sbctl/sbctl.conf (YAML: `keydir:` and `guid:`)
          pointing at secureBoot.pkiBundle.
          Fixes a live wart: lanzaboote only writes that file on KEYLESS
          (autogenerate) hosts, so on a "stable"-keyed host `sbctl status`
          reports not-installed and `sbctl verify` fails on every ESP
          file for a pure configuration reason, not a real signature
          problem -- and nixboot-verify cannot check real signatures
          until this file exists and is correct.

          Inert unless secureBoot.pkiBundle is actually set: with no
          bundle there is no path to point sbctl at, and writing the file
          anyway would name a directory that cannot exist. Leaving this
          at its default on a host that has no PKI is therefore harmless
          rather than something to remember to turn off.
        '';
      };
    };
    ## ── Tools (per-tool, sibling hardware-power module shape -- no lumped
    ## tools.enable) ─────────────────────────────────────────────────────
    ## Deliberately not a single toggle: a host that wants signature CLIs
    ## should not silently acquire an NVRAM-backup tool it never asked for,
    ## and "which tool is on this box, and why" should be readable straight
    ## from the host file, the same discipline that sibling module states.
    tools = {
      sbctl.enable = lib.mkOption {
        type = lib.types.bool;
        default = cfg.secureBoot.enable;
        description = "Is the sbctl key/enrollment/signature-status CLI on PATH? Defaults to secureBoot.enable, since sbctlCompat's whole point is a working `sbctl status` on this box -- override to false only to strip the tool while keeping the config file nixboot-verify can still fail loudly against.";
      };

      sbsigntool.enable = lib.mkOption {
        type = lib.types.bool;
        default = cfg.secureBoot.enable;
        description = "Is `sbsign`/`sbverify` on PATH? `sbverify --cert <pkiBundle>/keys/db/db.pem <file>` is the only way to hand-check a signature nixboot-verify already checked programmatically, and it is the tool any future extraEntries-style UKI signing would shell out to -- kept separate from tools.sbctl because sbctl's own signing path and a bare sbsigntool check answer different questions when they disagree.";
      };
    };
  };
  config = lib.mkIf cfg.enable (lib.mkMerge [
    # Only with the optional lanzaboote module composed; secureBoot.enable asserts
    # loader.program = "lanzaboote", which in turn asserts that composition (modules/nixboot.nix).
    (lzbt.writes {
      pkiBundle = lib.mkIf cfg.secureBoot.enable (lib.mkOverride 500 cfg.secureBoot.pkiBundle);
      autoGenerateKeys.enable = lib.mkIf cfg.secureBoot.enable (
        lib.mkOverride 500 (cfg.secureBoot.keySource == "autogenerate")
      );
    })
    {
          # ── generate-sb-keys landlock/ENOENT workaround (autogenerate path only) ──
          # CONFIRMED BY DIRECT REPRODUCTION on the source host:
          # lanzaboote's `generate-sb-keys.service` runs plain `sbctl create-keys` with its landlock
          # sandbox left on. `sbctl create-keys` adds a Landlock RWDirs rule for the GRANDPARENT of
          # `keydir` (`dirname(pkiBundle)`) WITHOUT `IgnoreIfMissing()`. On a genuine first boot that
          # parent does not exist yet -- nothing pre-creates it -- so Landlock's `open(O_PATH)` on
          # that path fails with ENOENT and `sbctl create-keys` exits 1 BEFORE creating any directory
          # or writing any key: the service fails silently and `<pkiBundle>/keys/db/db.key` never
          # appears. `--disable-landlock` skips the landlock setup entirely and succeeds. Gated on
          # the SAME condition lanzaboote itself gates the unit's existence on
          # (`autoGenerateKeys.enable`, written just above) -- this override is inert, not merely
          # absent, on a "stable" host, since the unit itself does not exist there.
          systemd.services.generate-sb-keys =
            lib.mkIf (cfg.secureBoot.enable && cfg.secureBoot.keySource == "autogenerate")
              {
                serviceConfig.ExecStart = lib.mkForce "${pkgs.sbctl}/bin/sbctl create-keys --disable-landlock";
              };

          # A systemd initrd is deliberately not owned here. Remote unlock asserts that
          # the composing host's initrd is a systemd one (on older nixpkgs via the
          # `boot.initrd.systemd.enable` switch, which upstream has since removed and thus
          # made unconditional), while a host using only the other nixboot mechanisms
          # remains free to choose its initrd implementation where a choice still exists.

          # Console ordering: reorder, never drop. Both console= parameters are
          # ALWAYS present when console.primary is managed -- removing
          # console=ttyS0 would silence the serial LUKS prompt and the serial
          # getty everywhere, headless boxes and the entire CI suite at once.
          # Only the LAST console= becomes /dev/console -- see console.primary's
          # own description for the full reasoning.
          #
          # PLAIN priority here -- DELIBERATELY NOT `mkOverride 500`, unlike every
          # `boot.loader.*` write in this file (see the priority-discipline note at
          # the top). THE GAP THIS CLOSES (found consuming this module on a real,
          # otherwise-ordinary host): `boot.kernelParams` is a LIST-typed option,
          # and NixOS's module system does not "concatenate regardless of
          # priority" the way the top-of-file note's `boot.loader.*` reasoning
          # assumes -- it picks ONE winning priority TIER for the option and
          # merges only THAT tier's contributions, discarding every other tier
          # WHOLESALE. `boot.loader.*` options are each a single SCALAR value, so
          # `mkOverride 500` beating a profile's `mkDefault` (1000) while losing
          # to a host's own plain `=` (100) is exactly "the more specific
          # definition wins, cleanly" -- there is only ever one winning value
          # either way. `boot.kernelParams` is different in kind: on any
          # non-trivial host MULTIPLE unrelated modules each contribute their OWN
          # plain-priority (100) kernel parameters that all need to coexist
          # (kernel/security/power-management defaults, a board-specific
          # `video=` fix, etc.) -- confirmed live: a host with nothing more exotic
          # than its own plain `boot.kernelParams = [ "video=..." ];` line
          # silently lost EVERY console= entry this module tried to add, because
          # that plain-100 tier out-ranked (and therefore fully excluded) this
          # write's `mkOverride 500` tier -- nixboot-verify's own Check 7 below
          # exists specifically to catch this class of loss at runtime, but the
          # right fix is to not manufacture the conflict in the first place. Once
          # this is plain (100, the same tier basically everything else already
          # uses for this option), it CONCATENATES with every sibling
          # contributor instead of racing them for a tier that usually loses.
          environment.etc."sbctl/sbctl.conf" = lib.mkIf sbctlConfWritten {
            # sbctl.conf is YAML -- confirmed against sbctl.conf(5) as shipped by the sbctl
            # this module actually puts on PATH ("The sbctl configuration file is a YAML
            # file"), which documents `keydir:` (default /var/lib/sbctl/keys) and `guid:`
            # (default /var/lib/sbctl/GUID) as the two fields that aim sbctl at an already
            # existing PKI instead of the one it would have created itself.
            #
            # An earlier draft of this write guessed a TOML-shaped `keydir = "..."` instead.
            # sbctl's YAML parser read that as a bare string where it wanted a mapping and
            # bailed out of EVERY invocation -- `status`, `verify`, all of it -- and, because
            # sbctl still exits 0 on a config parse error, it did so without a nonzero status
            # for anything to trip over. nixboot-verify's Check 5 is what actually caught it,
            # which is exactly why this file and that check ship together: the file is the
            # part that can be wrong, the check is the part that says so.
            #
            # Rendered through builtins.toJSON rather than string interpolation. JSON is a
            # strict subset of YAML, so this is valid input by construction rather than by
            # having got the punctuation right, and it gets correct quoting and escaping for
            # free on any pkiBundle path -- one containing a ':' or a leading '#' would
            # silently reparse as something else entirely if these fields were pasted into a
            # hand-written YAML template.
            #
            # `guid` names the same <bundle>/GUID file nixboot-enroll-sb mints and then stages
            # into /var/lib/sbctl. Pointing at it is what makes a bare `sbctl status` report
            # the real owner GUID rather than silently falling back to a /var/lib/sbctl/GUID
            # default that need not exist; naming it before enrollment has created it is
            # harmless (sbctl reports an empty GUID and carries on), so this needs no
            # first-boot special case.
            text = builtins.toJSON {
              keydir = "${cfg.secureBoot.pkiBundle}/keys";
              guid = "${cfg.secureBoot.pkiBundle}/GUID";
            };
          };
          environment.systemPackages =
            lib.optional cfg.tools.sbctl.enable pkgs.sbctl
            ++ lib.optional cfg.tools.efitools.enable pkgs.efitools
            ++ lib.optional cfg.tools.sbsigntool.enable pkgs.sbsigntool
            ++ lib.optional (cfg.secureBoot.enrollTool.enable && cfg.secureBoot.enable) enrollSb
            ++ map (name: lib.getAttr name pkgs) cfg.firmware.packageNames;
          # Exposed unconditionally (like `system.build.extraEntryMaintainers` /
          # `nixbootRegisterBootEntry` above) so `nix flake check` forces and
          # shellchecks this derivation even on a host, or a check fixture, that
          # never turns on `secureBoot.enrollTool.enable && secureBoot.enable` --
          # see the `enrollSb` binding's own comment for why this closes a real
          # coverage gap nixnas's own `system.build.sbEnroller` already avoided.
          system.build.nixbootEnrollSb = enrollSb;
    }
  ]);
}
