# SPDX-License-Identifier: MIT OR Apache-2.0
# modules/nixboot.nix
#
# ONE declarative boot stance per host: firmware handoff through to
# switch-root. This exists because the boot domain had been living inside a
# single appliance distribution's own `nixnas.boot.*` option tree -- correct
# for that appliance, and no reuse path for any other host. Boot is not an
# appliance concern; every machine has one. Shaped after a sibling per-host
# hardware-power module in the same house style: prose options, one knob one
# owner, and a *-verify
# service because a boot setting that is requested and silently refused is
# worse here than anywhere else -- the only evidence appears at the NEXT
# boot, on hardware with a ~15-minute POST and (on some server boards) a
# keyboard-dead IPMI-KVM during the UEFI phase. Every boot-affecting change
# on hardware like that is effectively unvalidated until the next real
# boot, and must be treated as such.
#
# SCOPE -- what this module owns, so no knob has two managers:
#   OWNED : which program installs to the ESP (loader.program: systemd-boot,
#           lanzaboote, limine, or none) and every knob of ITS menu that
#           actually transfers across all three (timeout/editor/efiVariables)
#           -- consoleMode does NOT (asserted below: it is a systemd-boot-
#           family-only concept, limine's own menu resolution is a different
#           option with a different value shape, see loader.consoleMode's own
#           doc); whether a failed bootloader install aborts the switch
#           (loader.graceful) or self-heals every boot (loader.selfHeal) --
#           BOTH also systemd-boot-family-only (asserted below): limine has
#           no `graceful`-shaped install-failure knob, and selfHeal's unit
#           hardcodes `bootctl`, a binary limine never uses;
#           the DECLARED shape of the ESP (esp.*) for assertions and
#           verify -- see below, nixboot never creates any of it; how many
#           past generations stay in the menu (generations.keep) and
#           whether the lanzaboote stub counts down failed boots
#           (bootCounting.tries); the Secure Boot posture (secureBoot.*)
#           and its operator-run enrollment command; the per-tool CLI
#           exposure for sbctl/efitools/sbsigntool; firmware maintenance and
#           local SMBIOS inventory tools (firmware.fwupd and firmware.dmidecode);
#           the initrd-SSH remote unlock surface (remoteUnlock.*) -- NIC-up + sshd in the
#           initrd, its TPM2-sealed systemd credential host identity, and
#           the self-healing seal service that survives a Secure Boot key
#           enrollment -- while only READING the TPM2 enable/pcrs/device
#           values it seals against, never declaring that policy itself
#           (see remoteUnlock.tpm2.* below and the NOT note underneath);
#           SECOND, non-default UKIs on the same ESP (extraEntries.*,
#           modules/extra-entries.nix) -- built and signed by the same
#           ukify+sbsign pipeline, placed under an operator-named file,
#           retained as an explicit bounded UKI history and optionally
#           registered as an idempotent firmware NVRAM boot entry --
#           deliberately independent of generations.keep/bootCounting.tries
#           (which only ever govern loader.program's OWN generations) and
#           of secureBoot.enable (see extraEntries.*.sign.enable's own
#           description for why signing an extra entry cannot be derived
#           from a policy that requires loader.program == "lanzaboote");
#           and nixboot-verify, which reads every one of the above back
#           from the live system; whether the initrd must be able to find
#           and drive a USB-attached boot device at all (media.usb.enable)
#           -- the one knob in this file that is DELIBERATELY independent
#           of `cfg.enable` (see that option's own doc, and the config-side
#           comment where it is wired, for why: the same "usable without
#           taking on this module's whole boot-stance ownership" shape
#           `extraEntries.*`'s unconditionally-exposed build outputs
#           already use).
#   NOT   : the ESP is never partitioned, formatted, or mounted here --
#           that is disko (modules/nixos/disko/*.nix on these hosts) or,
#           on a host running nixnas, its `disko.memSize` appliance layout.
#           nixboot only DECLARES where an ESP that already exists lives
#           (esp.mountPoint) and what must already be true about it
#           (esp.byLabel, esp.capacityMiB) so it can assert and verify. The
#           same line applies to `media.usb.enable`: it says nothing about
#           the STICK a USB-booted host actually uses -- device path, image
#           size, ESP size, partition count are all geometry that stays
#           with whoever lays out that stick (e.g. nixnas's own
#           `boot.usb.*`); this module only ever answers whether the
#           initrd can see a USB device at all.
#   NOT   : kernel selection -- line/CPU level/lto, the ZFS kernel module
#           pairing, the kernel source's substituter, kernel floors. A
#           foreign domain by the same rule that put PCI/USB power in
#           nixpower and not nixbmc: it is nixkernel's (corbet-nix/nixkernel),
#           whose fallback entry is a specialisation this module's loaders
#           list like any other.
#   NOT   : disk-layout identity -- LUKS members, ZFS pool import, the
#           store/hot vs store/usb split, and impermanence/persist.*. Nixboot
#           never releases a disk key. Its TPM use is limited to the
#           per-device initrd-SSH host identity. The initrd console keymap is
#           real and evidenced but is NOT implemented in this first cut.
#   NOT   : power policy (nixpower's `sleep.allowed`, ASPM, EPP) even
#           though a suspend/resume cycle is boot-adjacent. Two managers
#           on one kernel-param list is exactly the mistake nixpower's own
#           header warns against.
# OPTIONAL BACKEND THIS MODULE DOES NOT PROVIDE (lanzaboote): `boot.lanzaboote.*`
# is not a stock NixOS option -- it is defined by the separate lanzaboote
# flake's own NixOS module, which nixboot never imports and has no flake input
# for. The dependency is one-directional and OPTIONAL: a host composes that
# module only when it sets loader.program = "lanzaboote".
#   - loader.program = "systemd-boot" | "limine" | "none": the lanzaboote module
#     is not needed and not touched. When it IS composed anyway (a fleet that
#     adds it globally), nixboot stays the single owner of its enable knob and
#     writes `boot.lanzaboote.enable = mkOverride 500 false`, so a profile's
#     mkDefault cannot enable it next to another loader.
#   - loader.program = "lanzaboote": every `boot.lanzaboote.*` write (enable,
#     pkiBundle, autoGenerateKeys.enable, bootCounting.initialTries, package)
#     exists only when the lanzaboote module is composed, and an assertion
#     below tells the operator to compose it when it is not. The lanzaboote
#     options are therefore never DEFINED on a host that did not bring them --
#     a definition of an undeclared option is an eval error even under `mkIf
#     false`, so the guard is structural (lib/lanzaboote-guard.nix), not a
#     condition.
# This keeps a consumer's evaluation and lock file free of the lanzaboote flake
# and everything it pulls in unless the host actually uses it.
#
# `loader.program = "limine"` needs NO SUCH COMPOSITION STEP: unlike
# lanzaboote, `boot.loader.limine.*` ships INSIDE nixpkgs itself
# (nixos/modules/system/boot/loader/limine/limine.nix, landed as a stock
# module -- nothing to add to a host's module list, nothing this flake
# could accidentally break by not tracking it). This is also why limine's
# own eval-tests in checks/default.nix need no fake stand-in module the way
# `fakeLanzabooteModule` does there for the lanzaboote fixtures: nixpkgs
# already provides the real thing.
#
# PRIORITY DISCIPLINE -- read before touching any `boot.loader.*` write in
# this file: always `lib.mkOverride 500`, NEVER `lib.mkForce`. `mkOverride
# 500` beats a profile's `mkDefault` (priority 1000, e.g. base.nix's
# `boot.loader.grub.enable = mkDefault true`) while still losing cleanly to
# a host's own plain `=` (priority 100) or `mkForce` (priority 50) --
# no eval error, the more specific definition just wins, silently and
# correctly. Two image hosts already carry `boot.loader.grub.enable =
# mkForce false;` in their own host files; if this module also reached for
# `mkForce` for a DIFFERENT desired value anywhere, that would be two
# same-priority definitions disagreeing -- an eval error, not a warning.
# `mkOverride 500` is the only priority that cannot collide with a host's
# `mkForce` no matter what either side wants.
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
  inherit (facts)
    isSystemdBootFamily
    isLimine
    sealActive
    ru
    sbctlConfWritten
    espProjectedMiB
    ;
in
{
  imports = [
    ./nixboot-loader.nix
    ./nixboot-esp.nix
    ./nixboot-secure.nix
    ./nixboot-remote.nix
    ./nixboot-verify.nix
    ./firmware-tools.nix
    ./tool-options.nix
  ];

  options.nixboot = {
    enable = lib.mkEnableOption "nixboot: one declarative boot stance for this host, firmware handoff through to switch-root";
    ## ── Media: is the boot device fixed internal storage, or a USB stick
    ## that might be plugged into any spare box? DELIBERATELY independent of
    ## `cfg.enable` -- see the config-side comment on `media.usb` below for
    ## why, and `extraEntries.*` for the one other surface in this module
    ## with the same shape.
    media = {
      usb.enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Does the initrd need to find and drive a USB-ATTACHED storage
          device before ANY root filesystem exists -- because the boot
          device (and, usually, the whole OS store) is a USB stick rather
          than storage fixed inside the machine? When true, nixboot adds
          the kernel modules early userspace needs to even SEE such a
          device to `boot.initrd.availableKernelModules`: `usb_storage`,
          `uas`, and the two common USB host-controller drivers --
          `xhci_pci` (USB 3) and `ehci_pci` (USB 2). Without them the
          stage-1 boot hangs waiting for a root device it can never see,
          since only what THIS list names ships in the initrd (the full
          stage-2 module tree is not available yet).

          DELIBERATELY INDEPENDENT of `loader.efiVariables`: a stick can
          rely on the removable-media EFI fallback path while the initrd
          it boots reads from FIXED storage once switch-root happens (an
          appliance image meant to be portable but with its real store
          elsewhere), and a USB-attached device can legitimately keep
          `efiVariables = "write"` if it is a dongle permanently wired
          into one specific machine and never swapped. nixboot does not
          derive one from the other -- it only warns when the common,
          field-proven combination (`media.usb.enable = true` with
          `loader.efiVariables = "write"`) looks like a host that forgot
          to say "removable" (see the warnings list, below).

          The SIZE of the stick, its partition layout, and the filesystem
          the store itself uses are NOT this option's business -- those
          stay with whoever lays out the disk (a disk-layout tool's own
          geometry options); this option only ever answers "can the
          initrd SEE a USB device at all".
        '';
      };
    };
  };

  config = lib.mkMerge [
    # ── media.usb: DELIBERATELY independent of `cfg.enable` ─────────────────
    # A consumer who wants nixboot to own its WHOLE boot stance sets
    # `nixboot.enable = true` and gets everything below this block. A
    # consumer who already owns its own loader/Secure Boot/remote-unlock
    # wiring (the exact position a sibling appliance distribution's own
    # boot glue is in today) should not have to take all of that on just to
    # reuse this ONE mechanism -- so it is wired unconditionally, the same
    # shape `extraEntries.nix` already uses for its own unconditionally-
    # exposed `system.build.extraEntryMaintainers` (see that file's header).
    # `boot.initrd.availableKernelModules` is a list-type option that
    # MERGES across every module that contributes to it, so this needs no
    # priority discipline the way the `boot.loader.*` writes further down
    # do -- it can never collide with a host's own list, only add to it.
    {
      boot.initrd.availableKernelModules = lib.mkIf cfg.media.usb.enable [
        "usb_storage"
        "uas"
        "xhci_pci"
        "ehci_pci"
      ];
    }
    (lib.mkIf cfg.enable (
      lib.mkMerge [
        {
          assertions = [
            {
              # lanzaboote is the one OPTIONAL backend: its option tree comes from a module nixboot
              # does not import. Choosing it without composing that module would otherwise leave
              # the loader choice silently unapplied (every boot.lanzaboote.* write is skipped when
              # the options are absent), so refuse with the instruction instead.
              assertion = cfg.loader.program != "lanzaboote" || lzbt.composed;
              message = lzbt.composeMessage;
            }
            {
              assertion = cfg.bootCounting.tries == null || lib.elem cfg.loader.program [ "lanzaboote" "systemd-boot" ];
              message = "nixboot.bootCounting.tries is set but loader.program = \"${cfg.loader.program}\" has no boot counter, so it would silently do nothing. Boot counting exists on \"systemd-boot\" and \"lanzaboote\" only.";
            }
            {
              # limine's own Secure Boot model (sign the LOADER once, enroll a hash of the whole
              # rendered config -- see loader.program's own doc) shares no mechanism with this
              # subsystem, which is built entirely around per-UKI lanzaboote signing + sbctl. Reusing
              # secureBoot.enable for limine would silently promise a guarantee (per-generation signed
              # boot) it cannot deliver under that model -- refused outright rather than half-applied.
              assertion =
                !cfg.secureBoot.enable || (cfg.loader.program == "lanzaboote" && cfg.secureBoot.pkiBundle != null);
              message = "nixboot.secureBoot.enable = true requires loader.program = \"lanzaboote\" (the only loader this NixOS backend signs and verifies) and secureBoot.pkiBundle set (a signed chain with nowhere to keep its keys is not a real chain). limine's own Secure Boot model (whole-config-hash enrollment, not per-generation signing) is a different mechanism this subsystem does not cover; use boot.loader.limine.secureBoot.* directly on a NixOS host. The separate system-manager backend is a staged systemd-boot/UKI implementation.";
            }
            {
              # See loader.consoleMode/graceful/selfHeal's own option docs for exactly what each
              # writes and why limine has no equivalent to write it into. Grouped as one assertion
              # (rather than three) because all three fail for the identical reason: a systemd-boot/
              # bootctl-shaped knob has no meaning outside that family, and "requested but ignored" is
              # precisely the bug class this module exists to refuse, not merely the lanzaboote-only
              # mechanisms above.
              assertion =
                isSystemdBootFamily
                || (cfg.loader.consoleMode == null && !cfg.loader.graceful && !cfg.loader.selfHeal);
              message = "nixboot.loader.consoleMode / .graceful / .selfHeal are systemd-boot/lanzaboote-only (they write boot.loader.systemd-boot.* or hardcode bootctl) but loader.program = \"${cfg.loader.program}\". Drop whichever of consoleMode/graceful/selfHeal is set, or switch loader.program to \"systemd-boot\" or \"lanzaboote\".";
            }
            {
              # limine is the only loader nixboot drives that has a BIOS stage; for any other
              # program the value would be written nowhere -- a setting requested, quietly not applied.
              assertion =
                isLimine || (cfg.loader.biosDevice == null && cfg.loader.biosPartitionIndex == null);
              message = "nixboot.loader.biosDevice / .biosPartitionIndex are limine-only (they write boot.loader.limine.biosSupport/biosDevice/partitionIndex) but loader.program = \"${cfg.loader.program}\". Drop them, or switch loader.program to \"limine\". GRUB, the other BIOS loader, is never supported.";
            }
            {
              # Checksum verification is limine's own mechanism (BLAKE2b suffixes in limine.conf plus
              # hash_mismatch_panic); systemd-boot and lanzaboote have nothing it could be wired into,
              # so a value there would be a setting requested and quietly not applied.
              assertion = isLimine || cfg.loader.fileChecksums == null;
              message = "nixboot.loader.fileChecksums is limine-only (it writes boot.loader.limine.validateChecksums/panicOnChecksumMismatch) but loader.program = \"${cfg.loader.program}\". Drop it, or switch loader.program to \"limine\".";
            }
            {
              # A partition index names a partition ON a device; without biosDevice the index would
              # be written into limine's config but limine would never run bios-install.
              assertion = cfg.loader.biosPartitionIndex == null || cfg.loader.biosDevice != null;
              message = "nixboot.loader.biosPartitionIndex is set but loader.biosDevice is null -- the index only applies to the disk limine's BIOS stage is installed on. Set loader.biosDevice (e.g. \"/dev/sda\") or drop biosPartitionIndex.";
            }
            {
              # The delivery vehicle is the LANZABOOTE stub: it scans
              # \loader\credentials\*.cred and packs the sealed key into the
              # initrd. Plain systemd-boot boots kernel+initrd directly -- no
              # stub, no credential, so the sealed key would never arrive and
              # EVERY boot would lack the TPM-gated identity. Fail the build
              # instead of shipping a permanently-unpinnable unlock channel.
              assertion = !sealActive || cfg.secureBoot.enable;
              message = ''
                nixboot.remoteUnlock.enable requires nixboot.secureBoot.enable: only the
                lanzaboote UKI stub delivers the TPM2-sealed host-key credential into the initrd.
                Enable Secure Boot, or disable remote unlock and use a local/IPMI console.
              '';
            }
            {
              # SSH is key-only in the initrd, same as the running system's own
              # sshd -- an empty list here is a silently-inert remoteUnlock.enable,
              # exactly the "setting requested, quietly not applied" class of bug
              # this whole module exists to stop.
              assertion = !ru.enable || ru.authorizedKeys != [ ];
              message = "nixboot.remoteUnlock.enable is set but remoteUnlock.authorizedKeys is empty -- initrd sshd is key-only, so nothing could ever answer the unlock prompt over the network.";
            }
            {
              # An older systemd-creds does not know --refuse-null. The initrd's condition for sshd would fail on
              # every boot, and remote unlock would be off without a word.
              assertion = !ru.enable || lib.versionAtLeast (lib.getVersion config.boot.initrd.systemd.package) "259";
              message = "nixboot.remoteUnlock.enable needs systemd 259 or newer in the initrd: only from there on can systemd-creds refuse an SSH host key that was never sealed (--refuse-null).";
            }
            {
              # The sealed path's `LoadCredentialEncrypted`
              # / credential-aware `preStart` / `boot.initrd.systemd.storePaths` do
              # live entirely under `boot.initrd.systemd.services.*`, a tree nixpkgs'
              # own systemd-initrd module only ever renders when
              # `config.boot.initrd.systemd.enable = true` -- verified against that
              # module's own `config = mkIf (config.boot.initrd.enable && cfg.enable)`
              # gate). The network block below also writes
              # `boot.initrd.systemd.network.enable = true`, and that option's own module
              # (nixos/modules/system/boot/resolved.nix) defaults
              # `boot.initrd.services.resolved.enable` to
              # `config.boot.initrd.systemd.network.enable`, which that same module
              # then asserts CANNOT be true without systemd stage 1 ("'boot.initrd.
              # services.resolved.enable' can only be enabled with systemd stage 1").
              # So `remoteUnlock.enable = true` already fails to evaluate without
              # `boot.initrd.systemd.enable`, a fact this repo's own eval-tests
              # exposed. Refused here, with an honest explanation, rather than left for nixpkgs' own unrelated
              # resolved.nix assertion to surface with no mention of remoteUnlock at
              # all.
              #
              # nixpkgs has since REMOVED `boot.initrd.systemd.enable` (the scripted
              # initrd is gone; the systemd initrd is the only one). A removed option is
              # still declared, but with `visible = false` and an `apply` that throws as
              # soon as the value is forced -- so only read it while it is still a live
              # (visible) option. On a pin where it is gone the requirement holds by
              # construction, since every initrd is then a systemd initrd.
              assertion =
                !ru.enable
                || !(options.boot.initrd.systemd.enable.visible or true)
                || config.boot.initrd.systemd.enable;
              message = ''
                nixboot.remoteUnlock.enable requires boot.initrd.systemd.enable = true. The
                NIC/DHCP wiring writes boot.initrd.systemd.network.enable = true, which nixpkgs' own
                resolved.nix then refuses outside systemd stage 1 -- and the sealed host-key
                TPM-gated identity needs systemd credential delivery (LoadCredentialEncrypted),
                which the classic (non-systemd) initrd builder
                silently discards instead of erroring. Set boot.initrd.systemd.enable = true
                (nixnas's own boot glue does this directly), or
                set remoteUnlock.enable = false
                if this host is unlocked over IPMI-SOL / a physical console instead.
              '';
            }
          ];
          warnings =
            lib.optional
              (
                !cfg.generations.capacity.enable
                && cfg.esp.capacityMiB != null
                && espProjectedMiB * 100 > cfg.esp.capacityMiB * 75
              )
              ''
                nixboot: generic ESP projection is ~${toString espProjectedMiB} MiB (${toString cfg.generations.keep} normal generation(s) at a conservative 64 MiB each plus 64 MiB write reserve) against declared esp.capacityMiB = ${toString cfg.esp.capacityMiB}, over the 75% line. Enable generations.capacity on a small Lanzaboote ESP so this becomes a declared budget plus a booted-generation-safe pre-install collector, rather than relying on post-install garbage collection.
              ''
            ++ lib.optional (sbctlConfWritten && !cfg.tools.sbctl.enable) ''
              nixboot: secureBoot.sbctlCompat writes /etc/sbctl/sbctl.conf, but tools.sbctl.enable is false, so the sbctl binary that file exists for is not installed on this host. Either turn tools.sbctl.enable on or drop sbctlCompat -- a config file for an absent tool is exactly the kind of setting-that-does-nothing this module exists to surface, not to ship quietly.
            ''
            ++ lib.optional (cfg.media.usb.enable && cfg.loader.efiVariables == "write") ''
              nixboot: media.usb.enable is set (the initrd is wired to find a USB-attached boot device) but loader.efiVariables = "write" -- firmware then gets an NVRAM entry pointing at THIS specific device path, so a stick meant to move between boxes stops booting reliably the moment it is plugged into a different one (or even the same one after a port change that renumbers the USB topology). Set loader.efiVariables = "removable" unless this device is permanently, physically fixed to one machine.
            '';
        }
      ]
    ))
  ];
}
