# SPDX-License-Identifier: MIT OR Apache-2.0
# nixboot's system-manager backend for Arch-family hosts.
#
# This is intentionally a clean systemd-boot + UKI backend. A system-manager host has no
# NixOS `boot.*` surface and continues to use its native pacman kernel/mkinitcpio toolchain;
# NixBoot therefore renders the native contract and builds UKIs with `mkinitcpio --uki` rather
# than pretending to own a NixOS kernel closure.
#
# The migration is two-step on purpose. Enabling this module only declares the native packages.
# `stage.enable` renders manual stage/verify units, but does not start them. The stage writes a
# separate EFI/systemd loader and UKIs under a unique prefix; it deliberately leaves the current
# firmware entry and EFI/BOOT fallback untouched. A physical, one-time boot through the staged
# loader proves the chain before a later, separately reviewed firmware cutover or Secure Boot
# enrollment. This preserves a known-good boot path while making every desired file/versioned
# command declarative and reviewable.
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
  inherit (pkgsLib) microcodePackage nativePackages;
  filesLib = import ../lib/sysmgr-files.nix { inherit pkgs lib cfg; };
  inherit (filesLib) bootedKernelHookText;
in
{
  imports = [
    ./firmware-tools.nix
    ./tool-options.nix
    ./system-manager-loader.nix
    ./system-manager-cutover.nix
  ];

  options.nixboot.systemdBoot = {
    enable = lib.mkEnableOption "NixBoot's staged native systemd-boot and UKI backend";
    esp.mountPoint = lib.mkOption {
      type = lib.types.str;
      default = "/boot";
      description = "Mounted FAT ESP. This module never partitions, formats, or mounts it.";
    };
    firmwarePackage = lib.mkOption {
      type = lib.types.str;
      default = "linux-firmware";
      description = "Native firmware package kept with the boot-capable kernel set.";
    };
    archPackages = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      readOnly = true;
      description = "Native packages selected by this backend for a host-provided Arch reconciler.";
    };
    bootedKernel.hookText = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      description = "The generated pacman hook (same text the rendered file holds). Exposed for checks/system-manager.nix's static-text assertions; not a stable interface.";
    };
  };

  config = lib.mkMerge [
    {
      nixboot.systemdBoot.archPackages = if cfg.enable then nativePackages else [ ];
      nixboot.systemdBoot.bootedKernel.hookText = bootedKernelHookText;
    }
    (lib.mkIf cfg.enable {
      assertions = [
        {
          assertion = microcodePackage != null;
          message = ''
            nixboot.systemdBoot.enable requires nixcpu.capabilities.microcode.enable and an explicit
            bare-metal Intel/AMD NixCPU declaration. NixBoot only READS
            nixcpu.packages.bootMicrocode.archPackage to confirm early microcode was selected for
            this boot path; it never installs the package itself, so a host declares the vendor
            blob exactly once, in NixCPU.
          '';
        }
        {
          assertion = !cfg.stage.enable || cfg.kernelCmdline != null;
          message = "nixboot.systemdBoot.stage.enable requires an explicit kernelCmdline; never inherit a potentially temporary /proc/cmdline.";
        }
        {
          assertion = !cfg.stage.enable || cfg.kernels != [ ];
          message = "nixboot.systemdBoot.stage.enable requires at least one declared native kernel.";
        }
        {
          assertion = lib.length (lib.unique (map (kernel: kernel.id) cfg.kernels)) == lib.length cfg.kernels;
          message = "nixboot.systemdBoot.kernels must use unique UKI ids.";
        }
        {
          assertion = !cfg.secureBoot.enable || cfg.secureBoot.sbctlConfig != null;
          message = "nixboot.systemdBoot.secureBoot.enable requires secureBoot.sbctlConfig: declare a root-owned runtime sbctl configuration through the host's secret-delivery mechanism, never a Nix store key path.";
        }
        {
          assertion = !cfg.cutover.enable || cfg.stage.enable;
          message = "nixboot.systemdBoot.cutover.enable requires stage.enable: a final fallback/NVRAM change is only valid after the separate staged path exists.";
        }
        {
          assertion = !cfg.retireLimine.enable || cfg.cutover.enable;
          message = "nixboot.systemdBoot.retireLimine.enable requires cutover.enable: Limine is retired only after final systemd-boot fallback/NVRAM ownership is declared.";
        }
        {
          assertion = !cfg.retireLimine.enable || cfg.retireLimine.legacyArtifacts != [ ];
          message = "nixboot.systemdBoot.retireLimine.enable requires explicit legacyArtifacts; never use a broad directory deletion on an ESP.";
        }
        {
          assertion = !cfg.retireLimine.enable || cfg.retireLimine.protectedPaths != [ ];
          message = "nixboot.systemdBoot.retireLimine.enable requires protectedPaths to detect unintended changes to recovery or firmware artifacts.";
        }
      ];
    })
  ];
}
