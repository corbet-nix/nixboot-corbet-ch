# SPDX-License-Identifier: MIT OR Apache-2.0
{ pkgs }:
let
  lib = pkgs.lib;

  systemManagerSurfaceStub = { lib, ... }: {
    options = {
      systemd.services = lib.mkOption {
        type = lib.types.attrsOf lib.types.attrs;
        default = { };
      };
      environment.etc = lib.mkOption {
        type = lib.types.attrsOf lib.types.attrs;
        default = { };
      };
      assertions = lib.mkOption {
        type = lib.types.listOf lib.types.unspecified;
        default = [ ];
      };
      nixcpu.packages.bootMicrocode = {
        archPackage = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
        };
        vendor = lib.mkOption {
          type = lib.types.nullOr (
            lib.types.enum [
              "amd"
              "intel"
            ]
          );
          default = null;
        };
      };
    };
  };

  evalMod =
    modules:
    (lib.evalModules {
      modules = [
        systemManagerSurfaceStub
        { _module.args.pkgs = pkgs; }
      ]
      ++ modules;
    }).config;

  evalBoot =
    extra:
    evalMod [
      ../modules/system-manager-systemd-boot.nix
      extra
    ];
  assertionFails =
    extra:
    let
      cfg = evalBoot extra;
    in
    lib.any (assertion: !assertion.assertion) cfg.assertions;

  base = {
    nixcpu.packages.bootMicrocode = {
      archPackage = "intel-ucode";
      vendor = "intel";
    };

    nixboot.systemdBoot = {
      enable = true;
      kernels = [
        {
          package = "linux-cachyos";
          packageBase = "linux-cachyos";
          headersPackage = "linux-cachyos-headers";
          id = "cachyos";
        }
        {
          package = "linux-cachyos-lts";
          packageBase = "linux-cachyos-lts";
          headersPackage = "linux-cachyos-lts-headers";
          id = "cachyos-lts";
        }
      ];
      kernelCmdline = "rd.luks.name=example=cryptroot root=/dev/mapper/cryptroot rw";
    };
  };

  disabled = evalBoot { };
  declared = evalBoot base;
  firmwareTools = evalBoot (
    lib.recursiveUpdate base {
      nixboot.firmware = {
        fwupd.enable = true;
        dmidecode.enable = true;
      };
    }
  );
  efitools = evalBoot (
    lib.recursiveUpdate base {
      nixboot.tools.efitools.enable = true;
    }
  );
  hwdetect = evalBoot (
    lib.recursiveUpdate base {
      nixboot.tools.hwdetect.enable = true;
    }
  );
  plymouth = evalBoot (
    lib.recursiveUpdate base {
      nixboot.systemdBoot.plymouth.enable = true;
    }
  );
  missingMicrocode = assertionFails (
    lib.recursiveUpdate base {
      nixcpu.packages.bootMicrocode = {
        archPackage = null;
        vendor = null;
      };
    }
  );
  bootedKernelOff = evalBoot (
    lib.recursiveUpdate base {
      nixboot.systemdBoot.bootedKernel.verify.enable = false;
    }
  );
  staged = evalBoot (lib.recursiveUpdate base { nixboot.systemdBoot.stage.enable = true; });
  stagedSecure = evalBoot (
    lib.recursiveUpdate base {
      nixboot.systemdBoot = {
        stage.enable = true;
        secureBoot = {
          enable = true;
          sbctlConfig = "/run/nixboot/secure-boot/sbctl.conf";
        };
      };
    }
  );
  cutover = evalBoot (
    lib.recursiveUpdate base {
      nixboot.systemdBoot = {
        stage.enable = true;
        cutover.enable = true;
      };
    }
  );
  retirement = evalBoot (
    lib.recursiveUpdate base {
      nixboot.systemdBoot = {
        stage.enable = true;
        cutover.enable = true;
        retireLimine = {
          enable = true;
          legacyArtifacts = [ "/boot/limine.conf" ];
          protectedPaths = [ "/boot/EFI/Linux/nixrescue.efi" ];
        };
      };
    }
  );

  check = name: ok: detail: { inherit name ok detail; };
  stage = "nixboot-systemd-boot-stage";
  verify = "nixboot-systemd-boot-verify";
  cutoverUnit = "nixboot-systemd-boot-cutover";
  retireLimineUnit = "nixboot-systemd-boot-retire-limine";
  pacmanHook = "pacman.d/hooks/95-nixboot-systemd-boot.hook";
  bootedKernelUnit = "nixboot-booted-kernel-verify";
  bootedKernelHook = "pacman.d/hooks/96-nixboot-booted-kernel.hook";
  collectUnit = "nixboot-systemd-boot-collect";

  # Everything the stage script does BEFORE it reaches the capacity gate. Used to assert ordering
  # rather than mere presence -- the deadlock this fixes was a correctly-implemented collector
  # placed after the step it needed to unblock.
  stageBeforeCapacityGate = lib.head (
    lib.splitString "insufficient ESP capacity" staged.systemd.services.${stage}.script
  );

in
{
  inherit
    pkgs
    lib
    systemManagerSurfaceStub
    evalMod
    evalBoot
    assertionFails
    base
    disabled
    declared
    firmwareTools
    efitools
    hwdetect
    plymouth
    missingMicrocode
    bootedKernelOff
    staged
    stagedSecure
    cutover
    retirement
    check
    stage
    verify
    cutoverUnit
    retireLimineUnit
    pacmanHook
    bootedKernelUnit
    bootedKernelHook
    collectUnit
    stageBeforeCapacityGate
    ;
}
