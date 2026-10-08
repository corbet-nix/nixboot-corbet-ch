# SPDX-License-Identifier: MIT OR Apache-2.0
# modules/nixboot-loader.nix -- which program owns the ESP, and its menu.
#
# Composed into modules/nixboot.nix via `imports` (same `options.nixboot`
# namespace). Owns `loader.*` + `console.*` and the bootloader
# installation wiring: the `boot.loader` merge, lanzaboote enablement (only
# when the optional lanzaboote module is composed -- lib/lanzaboote-guard.nix),
# the console kernel command line, and the self-heal unit.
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
  inherit (facts) isSystemdBootFamily isLimine;
in
{
  options.nixboot = {
    loader = {
      program = lib.mkOption {
        type = lib.types.enum [
          "systemd-boot"
          "lanzaboote"
          "limine"
          "none"
        ];
        # NO default -- every enabled host must answer this in its own file.
        description = ''
          Which program owns this ESP? "lanzaboote" hands installation to
          lzbt and disables systemd-boot's own installer (they fight over
          the same ESP otherwise -- both would try to write loader.conf and
          the type-1/UKI entries). "none" is for hosts with no firmware of
          their own to hand off to, such as an LXC container.

          "limine" hands installation to `boot.loader.limine` (a stock
          nixpkgs module, unlike lanzaboote -- see this file's own "ONE
          EXTERNAL DEPENDENCY" header note for why that composition
          question does not even arise here). Its Secure Boot model is
          CATEGORICALLY different from lanzaboote's: instead of signing
          each generation's own UKI stub, limine signs the LOADER BINARY
          once and enrolls a BLAKE2b hash of the ENTIRE rendered
          limine.conf into it (`limine enroll-config`) -- a whole-config
          trust boundary, not a per-generation one. Because that model
          shares no mechanism with `secureBoot.*` (built entirely around
          sbctl + per-UKI lanzaboote signing) or `bootCounting.tries`
          (decremented by the lanzaboote stub specifically), both are
          asserted to require `loader.program == "lanzaboote"` and are
          therefore REFUSED outright on a limine host, below -- rather
          than silently doing something that looks similar but is not the
          same guarantee. `loader.graceful`, `loader.selfHeal` and
          `loader.consoleMode` are asserted off here too: all three are
          wired straight into `boot.loader.systemd-boot.*`/`bootctl`,
          which limine never touches (see each option's own doc).

          Also load-bearing: limine's own config file search order is
          FIXED and not configurable -- of the two paths this module knows
          about, `<esp.mountPoint>/limine/limine.conf` wins over
          `<esp.mountPoint>/limine.conf`, and whichever loses is ignored
          SILENTLY, not reported as a conflict. `nixboot-verify`'s Check 1
          places nixpkgs' own installer output at the winning path (it
          already does, unprompted) and separately WARNs if the losing,
          shadowed path also exists -- inert today, but it would become the
          ACTIVE config the moment the winning file ever goes missing, with
          zero warning from limine itself. The separate system-manager backend
          does not implement limine; it uses staged systemd-boot UKIs instead.
        '';
      };

      timeout = lib.mkOption {
        type = lib.types.nullOr lib.types.ints.unsigned;
        default = null;
        description = "How many seconds does the menu wait for a human before booting the default entry? null = don't manage. A 1-second flash is unusable for reaching the rollback menu; nixnas chose 5.";
      };

      editor = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "May someone at the console edit the kernel command line from the boot menu? NixOS defaults this true. Harmless under a signed UKI (the stub ignores an externally supplied cmdline) but loose posture on a host whose whole point is operator-owned keys -- turn it off there.";
      };

      consoleMode = lib.mkOption {
        type = lib.types.nullOr (
          lib.types.enum [
            "0"
            "1"
            "2"
            "auto"
            "max"
            "keep"
          ]
        );
        default = null;
        description = ''
          Which UEFI console resolution does the boot menu render at? null
          = don't manage. Writes `boot.loader.systemd-boot.consoleMode` --
          a systemd-boot/lanzaboote-only option (asserted below to require
          `loader.program` be one of those two). limine has its own,
          differently-shaped menu-resolution knob
          (`boot.loader.limine.style.interface.resolution`, a raw
          "WIDTHxHEIGHT" string, not this enum) that this option does not
          attempt to drive -- setting consoleMode on a limine host would
          write into `systemd-boot.consoleMode`, which limine never reads,
          exactly the silent no-op this module exists to refuse.
        '';
      };

      efiVariables = lib.mkOption {
        type = lib.types.enum [
          "write"
          "removable"
        ];
        # NO default -- see the description for why guessing wrong is an outage.
        description = ''
          Does firmware get an NVRAM boot entry for this host, or does it
          rely on the removable-media fallback path \EFI\BOOT\BOOTX64.EFI?
          Named for the decision itself, not for the underlying
          `boot.loader.efi.canTouchEfiVariables`, because that option's
          name hides the real incident it can cause: "write" on a box that
          only ever boots via the fallback path makes `bootctl status`
          return non-zero, which aborts the bootloader-install step of
          EVERY switch-to-configuration. "removable" is also what lets a
          nixrescue USB stick boot on any spare box regardless of what is
          already in that box's NVRAM.
        '';
      };

      graceful = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Should a bootloader-install failure during switch-to-configuration
          be a warning instead of aborting the switch? Kept separate from
          efiVariables on purpose -- a PULL-only host with no console to fix
          a stuck switch needs both, but they answer different questions
          and a host can legitimately want only one. Writes
          `boot.loader.systemd-boot.graceful` -- systemd-boot/lanzaboote
          only (asserted below): limine's own installer
          (`limine-install.py`, shipped by nixpkgs) has no equivalent
          "warn instead of abort" flag to wire this into.
        '';
      };

      selfHeal = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Does this host's ESP arrive without ever having run `bootctl
          install` -- a VM-less repart-baked image whose disk was written
          by a build step, not by a live NixOS activation? Every boot must
          then re-assert the install. When true this ships a oneshot
          running `bootctl --esp-path=<esp.mountPoint> --graceful install`,
          adding `--no-variables` exactly when `efiVariables = "removable"`.
          Thus a host declaring `"write"` also repairs its NVRAM entry,
          while a fallback-only host never attempts that write.
          `SuccessExitStatus = "0 1"`, guarded by
          `ConditionPathIsMountPoint=<esp.mountPoint>` so it is a no-op
          before the ESP is mounted rather than a boot-blocking failure.

          Hardcodes `bootctl` -- systemd-boot/lanzaboote only (asserted
          below). Running `bootctl install` against an ESP limine owns
          would not merely no-op: it would write systemd-boot's OWN
          `\EFI\systemd\systemd-bootx64.efi` and `loader.conf` onto that
          ESP, actively contending with whatever limine already placed
          there for the removable/NVRAM boot path -- the exact
          two-managers-one-knob failure this whole module exists to
          prevent, not a merely inert setting.
        '';
      };

      biosDevice = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "/dev/sda";
        description = ''
          Which whole disk gets limine's BIOS stage 1 (the MBR boot code), so
          one disk boots under BOTH BIOS and UEFI (a hybrid disk)? null =
          UEFI only, nixpkgs' own limine defaults apply. When set, this
          writes `boot.loader.limine.biosSupport = true`,
          `boot.loader.limine.biosDevice` and keeps
          `boot.loader.limine.efiSupport = true`, so the same
          `switch-to-configuration` installs the BIOS stage and the EFI
          binaries onto the same ESP.

          limine-only (asserted below): GRUB is never supported, and no other
          loader nixboot drives has a BIOS stage. Pair it with
          `efiVariables = "removable"`: a box that boots through BIOS has no
          efivarfs, so "write" would make the NVRAM update fail there.
          `limine-install` does not abort on a failed stage 1 deployment, so
          read its output (or the MBR) once after the first install.
        '';
      };

      biosPartitionIndex = lib.mkOption {
        type = lib.types.nullOr lib.types.ints.positive;
        default = null;
        example = 1;
        description = ''
          The 1-based GPT index of the BIOS boot partition (type EF02) on
          `biosDevice` that holds limine's stage 2. Required in practice on a
          GPT disk, where there is no gap after the MBR to embed it in; null
          is only right on an MBR-partitioned disk. Writes
          `boot.loader.limine.partitionIndex`. Only valid together with
          `biosDevice` (asserted below). nixboot never creates the partition;
          the storage owner does (same split as the ESP, see `esp.*`).
        '';
      };

      fileChecksums = lib.mkOption {
        type = lib.types.nullOr (
          lib.types.enum [
            "off"
            "warn"
            "enforce"
          ]
        );
        default = null;
        example = "enforce";
        description = ''
          Does limine check the BLAKE2b checksum of every file it loads (the
          kernel, the initrd, the initrd secrets, wallpapers) before booting
          it? null = don't manage, nixpkgs' own limine defaults apply
          (checksums are recorded, a mismatch only warns). Otherwise:

            "off": no checksum is recorded in `limine.conf` and none is
              checked.
            "warn": the installer appends `#<blake2b>` to every file path in
              `limine.conf` and limine verifies it at boot, but a mismatch
              only shows a warning and the boot continues.
            "enforce": same, and a mismatch is a fatal error at boot
              (`hash_mismatch_panic: yes`), so a corrupted or half-written
              kernel or initrd is never executed. nixpkgs defaults
              `boot.loader.limine.enrollConfig` to the value of
              `panicOnChecksumMismatch`, so this also enrolls a BLAKE2b hash
              of the whole `limine.conf` into the UEFI loader binary at each
              install (the BIOS stage has no such step); a UEFI boot then
              refuses a config that was edited behind the installer's back.

          Writes `boot.loader.limine.validateChecksums` and
          `boot.loader.limine.panicOnChecksumMismatch`. Pinning the value
          here also keeps the posture from drifting with a future nixpkgs
          default. limine-only (asserted below): no other loader nixboot
          drives has this mechanism. This detects accidental corruption of
          the files on the ESP; it is NOT a trust boundary, because without
          a signed loader (limine's Secure Boot model, which nixboot refuses
          to drive) anyone with write access to the ESP can replace the
          loader, the config and the hashes together.
          "enforce" trades availability for that integrity: a host whose
          ESP is damaged stays down until someone with console or rescue
          access repairs it, so pair it with a way to reach the console.
        '';
      };
    };
    ## ── Console (the `console=` kernel command line -- NOT the UEFI boot
    ## menu's loader.consoleMode above; that picks the menu's resolution,
    ## this picks /dev/console) ─────────────────────────────────────────────
    console = {
      primary = lib.mkOption {
        type = lib.types.nullOr (
          lib.types.enum [
            "video"
            "serial"
          ]
        );
        default = null;
        description = ''
          Which console becomes `/dev/console` -- i.e. which `console=`
          kernel parameter is LAST on the command line? null = don't manage,
          leave `boot.kernelParams`'s console= entries to whatever else (or
          nothing) sets them.

          Dropping a console= entry to demote it, instead of reordering,
          would silence that console's kernel log, getty, and
          password-agent prompt EVERYWHERE, not just stop it from being
          primary -- this option only ever reorders, never drops (see the
          config-side comment where the list is built).

            "video": `tty0` last -- the attached DISPLAY is `/dev/console`.
              Boot status messages, the emergency shell, and any
              interactive prompt (e.g. a LUKS passphrase, if the host's own
              crypto config wires one into the initrd) land on the monitor.
              Right for a human at the machine with a monitor + keyboard and
              no IPMI.

            "serial": console.serialDevice last -- the SERIAL port is
              `/dev/console`. For headless boxes administered over
              IPMI-SOL/BMC serial, and for a QEMU CI suite that observes the
              VM only through the serial port.

          Left nullable rather than given a default (unlike nixnas, which
          always defaults to "video"): nixboot targets hosts generically,
          and unlike the appliance this was ported from, it has no way to
          know a given host even HAS a console worth arbitrating. Where it
          IS wrong, the failure is silent, not loud -- a "video"-primary box
          with nobody at its monitor loses whatever prompt lands on
          `/dev/console` with no error -- the same class of footgun
          `loader.program` and `loader.efiVariables` above answer by
          refusing a default; this option answers it by refusing to guess
          that the host wants console management at all.
        '';
      };

      serialDevice = lib.mkOption {
        type = lib.types.str;
        default = "ttyS0";
        description = ''
          Which serial tty device is the "serial" half of console.primary's
          `console=` pair? Only read when console.primary != null. Default
          `ttyS0` is the first legacy UART -- what IPMI-SOL/BMC serial
          redirection and QEMU's `-serial` both present by default.
        '';
      };

      serialBaud = lib.mkOption {
        type = lib.types.ints.positive;
        default = 115200;
        description = ''
          Baud rate for console.serialDevice. Only read when console.primary
          != null. Default 115200 is the SOL/BMC and QEMU default rate.
          Changing it without also changing the far end (BMC config,
          `qemu -serial`, a physical null-modem's own setting) turns the
          console into line noise, not a slower prompt.
        '';
      };
    };
  };
  config = lib.mkIf cfg.enable (lib.mkMerge [
    # boot.lanzaboote.* is declared by the OPTIONAL external lanzaboote module, never by this
    # one (see the "OPTIONAL BACKEND" note in modules/nixboot.nix). It is written only when that
    # module is composed into the host: nixboot stays the single owner of the enable knob there
    # (mkOverride 500, so a profile's mkDefault cannot enable lanzaboote next to another loader),
    # and writes nothing at all on a host that never composed it. loader.program = "lanzaboote"
    # without the module is refused by an assertion in modules/nixboot.nix, not by a missing-
    # option evaluation error.
    (lzbt.writes {
      enable = lib.mkOverride 500 (cfg.loader.program == "lanzaboote");
    })
    {
          boot.loader = lib.mkMerge [
            # nixboot never supports grub, on any host, regardless of loader.program
            # -- always disable it so it cannot win by default (base.nix's
            # `mkDefault true`) on a host that forgot to say so itself. mkOverride
            # 500, never mkForce: see the priority-discipline note at the top of
            # this file for exactly why.
            { grub.enable = lib.mkOverride 500 false; }

            # `boot.loader.efi.canTouchEfiVariables` is the one write every real loader
            # (systemd-boot, lanzaboote -- which never redefines it, and limine, which reads it
            # directly to default its own `efiInstallAsRemovable`) shares unmodified -- see
            # loader.efiVariables' own doc for the incident this exists to prevent.
            (lib.mkIf (cfg.loader.program != "none") {
              efi.canTouchEfiVariables = lib.mkOverride 500 (cfg.loader.efiVariables == "write");
            })
            (lib.mkIf (cfg.loader.program != "none" && cfg.loader.timeout != null) {
              # `boot.loader.timeout` is ALSO a shared top-level option, read by systemd-boot,
              # lanzaboote (via the same stub) and limine's own installer alike -- no per-family
              # branch needed here, unlike every other write in this block.
              timeout = lib.mkOverride 500 cfg.loader.timeout;
            })

            # ── systemd-boot / lanzaboote family: everything below writes into the
            # `systemd-boot.*` namespace, which limine never reads at all (see isSystemdBootFamily's
            # own binding comment, and loader.consoleMode/graceful/selfHeal's option docs) ──
            (lib.mkIf isSystemdBootFamily {
              systemd-boot.enable = lib.mkOverride 500 (cfg.loader.program == "systemd-boot");
              systemd-boot.editor = lib.mkOverride 500 cfg.loader.editor;
              systemd-boot.graceful = lib.mkOverride 500 cfg.loader.graceful;
            })
            (lib.mkIf (isSystemdBootFamily && cfg.loader.consoleMode != null) {
              systemd-boot.consoleMode = lib.mkOverride 500 cfg.loader.consoleMode;
            })
            # generations.keep bounds the SAME configurationLimit for either loader
            # -- lanzaboote's ESP garbage collection inherits systemd-boot's own
            # option rather than defining a second one.
            (lib.mkIf isSystemdBootFamily {
              systemd-boot.configurationLimit = lib.mkOverride 500 cfg.generations.keep;
            })

            # ── limine: its OWN option tree, never systemd-boot's -- editor and generation-retention
            # concepts exist here too, just under different names and with no graceful/consoleMode
            # equivalent (asserted above). `efiInstallAsRemovable` needs no write of its own: its
            # default already reads `!efi.canTouchEfiVariables`, set above, and NixOS module defaults
            # are resolved against the FINAL merged config, not per-module snapshots, so it tracks
            # loader.efiVariables correctly with no extra wiring. ──
            (lib.mkIf isLimine {
              limine.enable = lib.mkOverride 500 true;
              limine.enableEditor = lib.mkOverride 500 cfg.loader.editor;
              limine.maxGenerations = lib.mkOverride 500 cfg.generations.keep;
            })
            # Hybrid BIOS + UEFI from one disk: the BIOS stage is opt-in via loader.biosDevice, and
            # efiSupport is pinned on so the UEFI half cannot be lost when biosSupport turns on
            # (nixpkgs defaults biosSupport to `!efiSupport`, so the two normally exclude each other).
            (lib.mkIf (isLimine && cfg.loader.biosDevice != null) {
              limine.efiSupport = lib.mkOverride 500 true;
              limine.biosSupport = lib.mkOverride 500 true;
              limine.biosDevice = lib.mkOverride 500 cfg.loader.biosDevice;
              limine.partitionIndex = lib.mkOverride 500 cfg.loader.biosPartitionIndex;
            })
            # File checksum verification: null leaves nixpkgs' own defaults alone (validate on,
            # panic off); a value pins both booleans so neither can drift with a future default.
            (lib.mkIf (isLimine && cfg.loader.fileChecksums != null) {
              limine.validateChecksums = lib.mkOverride 500 (cfg.loader.fileChecksums != "off");
              limine.panicOnChecksumMismatch = lib.mkOverride 500 (cfg.loader.fileChecksums == "enforce");
            })
          ];

          boot.kernelParams = lib.mkIf (cfg.console.primary != null) (
            if cfg.console.primary == "serial" then
              [
                "console=tty0"
                "console=${cfg.console.serialDevice},${toString cfg.console.serialBaud}"
              ]
            else
              [
                "console=${cfg.console.serialDevice},${toString cfg.console.serialBaud}"
                "console=tty0"
              ]
          );

          systemd.services.nixboot-self-heal = lib.mkIf cfg.loader.selfHeal {
            description = "nixboot: re-assert the bootloader install on an ESP that was baked into an image and never ran `bootctl install`";
            wantedBy = [ "multi-user.target" ];
            after = [ "local-fs.target" ];
            unitConfig.ConditionPathIsMountPoint = cfg.esp.mountPoint;
            serviceConfig = {
              Type = "oneshot";
              RemainAfterExit = true;
              ExecStart = "${pkgs.systemd}/bin/bootctl --esp-path=${cfg.esp.mountPoint} ${
                lib.optionalString (cfg.loader.efiVariables == "removable") "--no-variables "
              }--graceful install";
              SuccessExitStatus = "0 1";
            };
          };
    }
  ]);
}
