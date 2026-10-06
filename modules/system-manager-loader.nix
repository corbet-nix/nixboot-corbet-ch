# SPDX-License-Identifier: MIT OR Apache-2.0
# modules/system-manager-loader.nix -- staged loader backend (options + units).
#
# Composed into modules/system-manager-systemd-boot.nix via `imports`
# (same `options.nixboot.systemdBoot` namespace). Owns the kernel/UKI
# declaration surface plus the staging and booted-kernel verification
# units and pacman hooks. Build logic lives in lib/sysmgr-*.nix as plain
# functions; this file only wires their products into units and files.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nixboot.systemdBoot;
  pkgsLib = import ../lib/sysmgr-packages.nix {
    inherit pkgs lib cfg;
    nixcpuBootMicrocode = config.nixcpu.packages.bootMicrocode.archPackage or null;
    firmwarePackageNames = config.nixboot.firmware.packageNames;
    efitoolsEnable = config.nixboot.tools.efitools.enable;
    hwdetectEnable = config.nixboot.tools.hwdetect.enable;
  };
  inherit (pkgsLib) kernelType;
  filesLib = import ../lib/sysmgr-files.nix { inherit pkgs lib cfg; };
  stageLib = import ../lib/sysmgr-stage.nix {
    inherit pkgs lib cfg;
    inherit (filesLib) cmdlineFile loaderConfFile;
  };
  verifyLib = import ../lib/sysmgr-verify.nix {
    inherit pkgs lib cfg;
    inherit (filesLib) bootedKernelStatusFile;
    inherit (stageLib) stageScript;
  };
  inherit (verifyLib) verifyScript bootedKernelVerifyScript;
  inherit (stageLib) collectScript stageScript;
  inherit (filesLib) pacmanHookFile bootedKernelHookFile;
in
{
  options.nixboot.systemdBoot = {
    kernels = lib.mkOption {
      type = lib.types.listOf kernelType;
      default = [ ];
      description = "The native kernels NixBoot stages as UKIs and declares through the Arch backend.";
    };

    kernelCmdline = lib.mkOption {
      type = lib.types.nullOr lib.types.lines;
      default = null;
      description = "Exact kernel command line embedded in every staged UKI.";
    };

    ## ── Boot cosmetics: the one thing in this backend that is not a mechanism ──
    ## Everything else here answers "what boots this machine"; a splash answers "what does a
    ## human see while it does". It is here anyway because the two things a splash actually
    ## needs are this backend's own two surfaces and nobody else's -- the word `splash` on the
    ## KERNEL COMMAND LINE (`kernelCmdline` directly above, rendered into every staged UKI) and a
    ## `plymouth` HOOK in the initramfs generator (`mkinitcpio`, which this backend drives) -- and
    ## because plymouth's whole job is over before any desktop exists, so nothing on the desktop
    ## side can own it. The widening stops at selection; the gap is stated, not papered over.
    plymouth.enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Select `plymouth`, the graphical boot splash, into this backend's native package set.

        THIS OPTION SELECTS THE PACKAGE AND ARRANGES NOTHING ELSE, AND THAT GAP IS THE POINT. A
        splash needs three things; NixBoot does exactly one of them:

          1. the package -- this option, and the whole of it;
          2. `splash` on the kernel command line -- NOT arranged. `kernelCmdline` above is an
             opaque string this backend renders VERBATIM into every staged UKI; nothing here
             composes or appends to it, so the word is the consumer's to write. (The requirement
             is the vendor's own: plymouth's mkinitcpio hook says in its `help()` that it shows
             a splash "if the 'splash' kernel parameter is specified".)
          3. `plymouth` in `HOOKS=()` in `/etc/mkinitcpio.conf` -- NOT arranged, and not from
             here ever. NixBoot does not write that file; that is the same line
             `nixboot.tools.hwdetect` draws, for the same reason -- a declared `mkinitcpio.conf`
             with a second writer is a declaration that has quietly stopped describing the
             machine. The package ships the hook DEFINITION at
             `/usr/lib/initcpio/install/plymouth`, and a definition that no `HOOKS=()` names
             contributes nothing to the initramfs.

        SELECTING THE PACKAGE IS NOT INERT, WHICH IS PRECISELY WHY IT IS A BOOT DECISION AND NOT
        A LINE IN A PACKAGE LIST. Unlike `tools.efitools` / `tools.hwdetect`, whose entire effect
        is a binary on PATH, pacman's payload here rewires the stage-2 unit graph the moment it
        lands: the package ships its own `.wants` symlinks, pulling `plymouth-start.service` and
        `plymouth-read-write.service` into `sysinit.target` and `plymouth-quit.service` +
        `plymouth-quit-wait.service` into `multi-user.target`. And `plymouth-start.service` gates
        only on `ConditionKernelCommandLine=!plymouth.enable=0` and
        `ConditionVirtualization=!container` -- never on `splash` -- so on bare metal `plymouthd
        --mode=boot` starts on the next boot from the package alone, with no hook and no command
        line word anywhere. (Measured, not assumed: `pacman -Fl plymouth` for the symlinks and
        the unit files themselves out of package 26.134.222-2.)

        THE TRAP IS A COLD-BOOT ONE. `quiet splash` on a host whose initramfs carries no plymouth
        hook buys no splash and still pays the `quiet`: the kernel log is gone for exactly the
        boot that now has nothing in its place. On THIS backend there is no boot-menu escape from
        that -- the command line is baked into the UKI at build time, `loader.editor` defaults to
        false, and a signed UKI's stub ignores an externally supplied command line anyway. Nor is
        the fallback UKI one: it is built from the same `kernelCmdline`. Recovery is re-staging
        with a different declared command line or removing the package, both of which need the
        box to boot far enough to run them.

        DELIBERATELY NOT ASSERTED AGAINST `kernelCmdline`. NixBoot could grep that string for
        `splash` and refuse the mismatch, and elsewhere it would: a setting that does nothing is
        a bug here, not a shrug. It does not here because a splash rollout on a machine that must
        be physically rebooted is legitimately three separate steps -- package, hook, command
        line -- taken in whatever order the operator can test one at a time, and refusing the
        intermediate states would refuse the only safe way to do it. The command line stays
        opaque, as it is everywhere else in this backend.

        Arch plane only, for a DIFFERENT reason than `tools.hwdetect`'s (which is Arch-only
        because nixpkgs has no such package at all): nixpkgs does have plymouth, and NixOS's
        stock `boot.plymouth.*` already does the whole job -- initrd contents and kernel
        parameters both. NixBoot writing into that would be a second owner of a knob that already
        has one, so the NixOS backend declares nothing here and a NixOS host sets
        `boot.plymouth.enable` directly.
      '';
    };

    uki.prefix = lib.mkOption {
      type = lib.types.strMatching "[a-z0-9-]+";
      default = "nixboot";
      description = "Unique filename prefix below EFI/Linux; only files with this prefix are NixBoot-owned.";
    };

    loader = {
      default = lib.mkOption {
        type = lib.types.str;
        default = "@saved";
      };
      timeout = lib.mkOption {
        type = lib.types.ints.unsigned;
        default = 3;
      };
      editor = lib.mkOption {
        type = lib.types.bool;
        default = false;
      };
    };

    secureBoot = {
      enable = lib.mkEnableOption "sign staged NixBoot UKIs with a host-provisioned sbctl key";

      sbctlConfig = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = ''
          Root-owned runtime path to an sbctl configuration whose key and GUID paths are supplied
          outside the Nix store. NixBoot never copies, generates, or persists Secure Boot private
          material; the host's private secret-delivery module owns that lifecycle.
        '';
      };
    };

    bootedKernel.verify.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Run `nixboot-booted-kernel-verify` after boot and after every native kernel transaction:
        report whether the running kernel still has a module tree, and whether its release is
        still the one its native package installs. Defaults on, like the NixOS backend's own
        `verify.enable`, and for the same reason — the failure it names is silent by
        construction. Unlike `stage`, `cutover` and `retireLimine` this unit writes nothing
        outside its own status file, so it needs no manual gate; it never reboots, installs, or
        restores anything, and it is not a substitute for a module-preserving native hook.
      '';
    };
  };
  config = lib.mkIf cfg.enable (lib.mkMerge [
    {
      systemd.services = lib.mkMerge [
        (lib.mkIf cfg.bootedKernel.verify.enable {
          nixboot-booted-kernel-verify = {
            description = "NixBoot: report whether the booted kernel still matches the installed one";
            wantedBy = [ "multi-user.target" ];
            after = [ "multi-user.target" ];
            serviceConfig = {
              Type = "oneshot";
              RemainAfterExit = true;
            };
            script = bootedKernelVerifyScript;
          };
        })
        (lib.mkIf cfg.stage.enable (
          {
            nixboot-systemd-boot-stage = {
              description = "NixBoot: stage systemd-boot and native UKIs without cutover";
              # system-manager's switch script starts changed services even without WantedBy=. This
              # unit writes the ESP and must run only through the explicit pacman hook or an operator.
              restartIfChanged = false;
              serviceConfig = {
                Type = "oneshot";
                RemainAfterExit = true;
              };
              script = stageScript;
            };
            nixboot-systemd-boot-verify = {
              description = "NixBoot: verify staged systemd-boot and native UKIs";
              after = [ "nixboot-systemd-boot-stage.service" ];
              restartIfChanged = false;
              serviceConfig = {
                Type = "oneshot";
                RemainAfterExit = true;
              };
              script = verifyScript;
            };
            # Independently runnable, and deliberately NOT ordered after the stage unit. Staging already
            # collects first; this exists so an operator facing a full ESP can reclaim NixBoot's own
            # garbage without needing a staging run to succeed — the ordering that used to be impossible.
            nixboot-systemd-boot-collect = {
              description = "NixBoot: reclaim NixBoot-owned UKIs that no declared kernel wants";
              restartIfChanged = false;
              serviceConfig = {
                Type = "oneshot";
                RemainAfterExit = true;
              };
              script = collectScript;
            };
          }
        ))
      ];
      environment.etc = lib.mkMerge [
        (lib.mkIf cfg.bootedKernel.verify.enable {
          "pacman.d/hooks/96-nixboot-booted-kernel.hook" = {
            source = bootedKernelHookFile;
            replaceExisting = true;
          };
        })
        (lib.mkIf cfg.stage.enable {
          "pacman.d/hooks/95-nixboot-systemd-boot.hook" = {
            source = pacmanHookFile;
            replaceExisting = true;
          };
        })
      ];
    }
  ]);
}
