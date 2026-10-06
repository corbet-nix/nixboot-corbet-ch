# SPDX-License-Identifier: MIT OR Apache-2.0
# lib/mk-enroll-sb.nix -- the operator-run firmware key enrollment tool.
#
# Plain builder (never `_module.args`): `bootInstaller` arrives as an
# argument (the composing module reads `config.system.build.installBootLoader`
# itself). Built unconditionally so `nix flake check` forces and shellchecks
# it on every fixture, not just Secure Boot ones; the real `pkiBundle`
# enforcement stays the runtime `[ -z "$pki" ]` check inside.
{
  pkgs,
  cfg,
  bootInstaller,
}:
let
      # EVAL SAFETY, the same technique `extra-entries.nix`'s own `dbKeyDir`
      # uses (see its comment): `secureBoot.pkiBundle` is legitimately `null`
      # whenever `secureBoot.enable = false` (its type is `nullOr str`, no
      # default), and this derivation is now built UNCONDITIONALLY (exposed
      # as `system.build.nixbootEnrollSb` regardless of `secureBoot.enable`,
      # so `nix flake check` forces + shellchecks it on every fixture, not
      # just ones that turn Secure Boot on). Interpolating a `null` straight
      # into a Nix string throws "cannot coerce null to a string" at
      # DERIVATION-CONSTRUCTION time, not merely at runtime.
      # A poison placeholder keeps construction eval-safe either way; the
      # real enforcement stays the runtime `[ -z "$pki" ]` check below, which
      # still fires exactly the same friendly message on a genuinely-unset
      # bundle at a host that actually runs this tool.
      pkiBundleArg = if cfg.secureBoot.pkiBundle != null then cfg.secureBoot.pkiBundle else "";
      # `opromPolicy` is resolved at NIX eval time (a plain enum string, never a
      # shell-runtime variable) -- computed here as a Nix-level mapping rather
      # than as a shell `case` branching on an already-known-at-build-time
      # literal. A `case "${...}"` over a Nix constant is not just redundant,
      # it is a genuine shellcheck finding (SC2194, "this word is constant").
      opromFlag =
        {
          "tpm-eventlog" = "--tpm-eventlog";
          "microsoft" = "--microsoft";
          "none" = "";
        }
        .${cfg.secureBoot.opromPolicy};
      # The first installation of an autogenerate-key host is deliberately unsigned: the
      # signing key does not exist until generate-sb-keys runs on that host's first boot.
      # Firmware enrollment must therefore be preceded by the ordinary boot-loader installer,
      # which re-emits every ESP artifact with the now-present db key.  This is NixOS's
      # canonical installer handle (and includes nixboot's Lanzaboote retention wrapper when
      # enabled), rather than a second hand-written lzbt invocation that could drift from it.
in
    pkgs.writeShellApplication {
      name = "nixboot-enroll-sb";
      runtimeInputs = [
        pkgs.sbctl
        pkgs.util-linux
        pkgs.coreutils
      ];
      text = ''
        set -euo pipefail

        pki="${pkiBundleArg}"
        if [ -z "$pki" ]; then
          echo "nixboot-enroll-sb: nixboot.secureBoot.pkiBundle is not set." >&2
          exit 1
        fi

        # Readability check BEFORE touching firmware state, with a guided message: a bundle
        # path that resolves but whose key material was never actually staged (a fresh keydir
        # before generate-sb-keys / the TUI's own staging step has run) otherwise reaches
        # `sbctl enroll-keys` and fails with a raw, unexplained sbctl error instead of naming
        # the real cause.
        if [ ! -r "$pki/keys/db/db.key" ]; then
          echo "nixboot-enroll-sb: no Secure Boot key material at $pki/keys/db/db.key." >&2
          echo "  A stable-keyed host stages its PKI bundle onto this path BEFORE first boot" >&2
          echo "  (e.g. a build-machine step materialising sops-encrypted keys); an" >&2
          echo "  autogenerate host's own generate-sb-keys.service creates it on first boot" >&2
          echo "  instead -- if that unit exists and has not run yet, this is expected until" >&2
          echo "  it does. Either way, there is nothing to enroll yet." >&2
          exit 1
        fi

        # Firmware must be in Setup Mode (PK cleared) before enrollment.
        # SetupMode is efivarfs byte offset 4 -- bytes 0-3 are the
        # variable's attributes flag, not part of the value.
        setupmode_var="/sys/firmware/efi/efivars/SetupMode-8be4df61-93ca-11d2-aa0d-00e098032b8c"
        if [ ! -r "$setupmode_var" ]; then
          echo "nixboot-enroll-sb: cannot read $setupmode_var -- not a UEFI system, or efivarfs is not mounted." >&2
          exit 1
        fi
        setupmode() { od -An -tu1 -j4 -N1 "$setupmode_var" | tr -d '[:space:]'; }
        if [ "$(setupmode)" != "1" ]; then
          echo "nixboot-enroll-sb: firmware is NOT in Setup Mode (SetupMode=$(setupmode)). Clear the platform key (PK) from the UEFI setup menu first, then re-run this." >&2
          exit 1
        fi

        # sbctl needs a stable owner GUID; mint one into the bundle once
        # so re-enrollment (e.g. after a key rotation) is idempotent.
        if [ ! -s "$pki/GUID" ]; then
          uuidgen > "$pki/GUID"
        fi

        # Stage the bundle where sbctl looks by default, independent of
        # sbctlCompat's /etc/sbctl/sbctl.conf redirect -- this mirrors
        # what nixnas's original enrollment script did and is the path
        # actually exercised at enrollment time.
        install -d -m 0700 /var/lib/sbctl
        cp -a "$pki/keys" /var/lib/sbctl/keys
        cp -a "$pki/GUID" /var/lib/sbctl/GUID

        # ORDER IS SECURITY-CRITICAL. On an autogenerate host the ESP is initially unsigned;
        # enrolling db first would make the next boot reject every existing EFI artifact and
        # strand the machine in firmware. Re-sign while Setup Mode still permits this boot,
        # then enroll exactly the key which now verifies the on-disk chain.
        echo "nixboot-enroll-sb: signing the installed boot chain with the enrollment key..."
        ${bootInstaller}

        sbctl enroll-keys --disable-landlock ${opromFlag}

        # VERIFY, don't just hope: re-read SetupMode after enrollment and say what firmware
        # actually reports, rather than a static "you're done" regardless of outcome. Ported
        # from the nixnas appliance's own tool (field-proven 2026-07-04 caveat): many boards
        # keep REPORTING SetupMode=1 until the NEXT reboot even after a successful enrollment
        # -- the efivar is latched. That is a note, not a failure; sbctl's own exit status
        # above already aborted this script on a real failure.
        if [ "$(setupmode)" = "0" ]; then
          echo "nixboot-enroll-sb: firmware left Setup Mode -- keys are live."
        else
          echo "nixboot-enroll-sb: NOTE: SetupMode still reads 1. Many boards latch the reported value until the next reboot (field-proven); sbctl succeeded above, so proceed."
        fi

        echo "nixboot-enroll-sb: enrollment complete."
        echo "PCR 7 changes ONCE, right now -- any TPM-sealed secret (e.g. an initrd unlock key) sealed BEFORE this enrollment will need to be re-sealed AFTER it, or it will fail to unseal on the next boot."
        echo "Some boards latch SetupMode=1 in the efivar until the next reboot even though enrollment succeeded -- trust sbctl's exit status above, not a lingering SetupMode=1."
        echo "Next: reboot; verify with \`bootctl status\` (expect \"Secure Boot: enabled (user)\"); then set the firmware ADMIN PASSWORD -- without it, an evil maid can simply re-enter Setup Mode and swap the keys, undoing all of this."
      '';
    }
