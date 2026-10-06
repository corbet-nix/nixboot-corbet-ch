# SPDX-License-Identifier: MIT OR Apache-2.0
# lib/sysmgr-packages.nix -- native package set for the system-manager backend.
#
# Plain builders over explicitly passed inputs (never `_module.args`).
# `nixcpuBootMicrocode` arrives as an argument (the composing module reads
# `config.nixcpu.packages.bootMicrocode.archPackage or null` itself) so this
# file never reaches past its own inputs.
{
  pkgs,
  lib,
  cfg,
  nixcpuBootMicrocode,
  firmwarePackageNames,
  efitoolsEnable,
  hwdetectEnable,
}:
let
  microcodePackage = nixcpuBootMicrocode;

  kernelType = lib.types.submodule (
    { ... }: {
      options = {
        package = lib.mkOption {
          type = lib.types.str;
          description = "Native pacman kernel package to declare.";
        };
        packageBase = lib.mkOption {
          type = lib.types.str;
          description = "Expected content of /usr/lib/modules/<release>/pkgbase for this kernel.";
        };
        headersPackage = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          description = "Native headers package needed by this kernel's external modules, if any.";
        };
        id = lib.mkOption {
          type = lib.types.strMatching "[a-z0-9-]+";
          description = "Stable NixBoot UKI file suffix, distinct from the mutable kernel release.";
        };
        fallback = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Also build a fallback UKI without mkinitcpio's autodetect hook.";
        };
      };
    }
  );

  kernelPackages = lib.concatMap (
    kernel: [ kernel.package ] ++ lib.optional (kernel.headersPackage != null) kernel.headersPackage
  ) cfg.kernels;

  firmwareToolPackages = firmwarePackageNames;
  efitoolsPackage = lib.optional efitoolsEnable "efitools";

  # `hwdetect` -- the module-set LISTER, not a config writer; see its own option doc for why the
  # read-only half is the point. system-manager only: the package is Arch-family and nixpkgs has
  # no attribute for it at all (checked, not assumed), so unlike `efitools` there is no NixOS
  # counterpart for modules/nixboot.nix to select.
  hwdetectPackage = lib.optional hwdetectEnable "hwdetect";

  # `plymouth` -- boot COSMETICS, and deliberately NOT a member of tool-options.nix's `tools.*`
  # group. That group is shared with the NixOS backend and every member of it is a CLI whose
  # entire effect is being on PATH; plymouth is none of the three (see its option doc for what
  # selecting it actually rewires, and for the two things it does NOT arrange). Declaring it on
  # `nixboot.systemdBoot.*` instead makes "Arch plane only" structural rather than a promise in
  # prose: a NixOS host cannot set an option it does not have, so there is no silent no-op to
  # warn about -- it uses stock `boot.plymouth.*`.
  plymouthPackage = lib.optional cfg.plymouth.enable "plymouth";
  secureBootPackages = lib.optional cfg.secureBoot.enable "sbctl";

  # Microcode is deliberately absent from this list: it is a NixCPU-owned Arch package (see
  # `microcodePackage` above), installed once through NixCPU's own system-manager backend. Once
  # pacman has it installed, mkinitcpio's `-S autodetect` hook picks up the vendor ucode image on
  # its own -- NixBoot's UKI build needs the blob to exist, not to be the one that names it.
  nativePackages = lib.unique (
    [
      "mkinitcpio"
      "systemd-ukify"
      "efibootmgr"
      cfg.firmwarePackage
    ]
    ++ kernelPackages
    ++ firmwareToolPackages
    ++ efitoolsPackage
    ++ hwdetectPackage
    ++ plymouthPackage
    ++ secureBootPackages
  );

in
{
  inherit
    microcodePackage
    kernelType
    kernelPackages
    firmwareToolPackages
    efitoolsPackage
    hwdetectPackage
    plymouthPackage
    secureBootPackages
    nativePackages
    ;
}
