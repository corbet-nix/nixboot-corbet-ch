# SPDX-License-Identifier: MIT OR Apache-2.0
# modules/system-manager-cutover.nix -- one-time firmware cutover (options + units).
#
# Composed into modules/system-manager-systemd-boot.nix via `imports`
# (same `options.nixboot.systemdBoot` namespace). Owns `stage.enable`,
# `cutover.*`, and `retireLimine.*` plus the cutover/retirement units
# (still gated on `stage.enable`: staged units render together, the
# per-unit enables decide which ones act).
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nixboot.systemdBoot;
  filesLib = import ../lib/sysmgr-files.nix { inherit pkgs lib cfg; };
  stageLib = import ../lib/sysmgr-stage.nix {
    inherit pkgs lib cfg;
    inherit (filesLib) cmdlineFile loaderConfFile;
  };
  cutoverLib = import ../lib/sysmgr-cutover.nix {
    inherit pkgs lib cfg;
    inherit (stageLib) stageScript;
  };
  inherit (cutoverLib) cutoverScript retireLimineScript;
in
{
  options.nixboot.systemdBoot = {
    stage.enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Render manual `nixboot-systemd-boot-stage` and `nixboot-systemd-boot-verify` units.
        They are never wanted automatically: first activate the declaration, then stage and verify
        while physically present before changing firmware boot order or Secure Boot enrollment.
      '';
    };
    cutover = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Render the manual final-cutover unit. It replaces the active fallback loader and writes
          a systemd-boot EFI variable only after a verified staged-loader test. The unit is never
          wanted automatically.
        '';
      };

      efiBootOptionDescription = lib.mkOption {
        type = lib.types.str;
        default = "NixBoot systemd-boot";
        description = "Firmware boot-option description passed to bootctl during the final manual cutover.";
      };
    };
    retireLimine = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Render the manual post-boot Limine-retirement unit. It removes only the declared
          Limine packages, files, NVRAM entry, and native hooks after a physical systemd-boot
          boot has succeeded. It is never wanted automatically.
        '';
      };

      packages = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [
          "limine"
          "limine-mkinitcpio-hook"
        ];
        description = "Native packages removed with --nosave after the systemd-boot cutover is proven.";
      };

      legacyArtifacts = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Exact legacy Limine files to remove; directories are refused here and handled separately.";
      };

      legacyEmptyDirectories = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Legacy directories to remove only when empty after the exact artifact retirement.";
      };

      protectedPaths = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Non-NixBoot EFI paths whose complete SHA-256 file set must remain unchanged during retirement.";
      };
    };
  };
  config = lib.mkIf cfg.enable (lib.mkMerge [
    {
      systemd.services = lib.mkMerge [
        (lib.mkIf cfg.stage.enable (lib.mkMerge [
          (lib.mkIf cfg.cutover.enable {
            nixboot-systemd-boot-cutover = {
              description = "NixBoot: replace active fallback and create the systemd-boot firmware entry";
              after = [ "nixboot-systemd-boot-stage.service" ];
              restartIfChanged = false;
              serviceConfig = {
                Type = "oneshot";
                RemainAfterExit = true;
              };
              script = cutoverScript;
            };
          })
          (lib.mkIf cfg.retireLimine.enable {
            nixboot-systemd-boot-retire-limine = {
              description = "NixBoot: retire Limine only after a proven systemd-boot cutover";
              after = [ "nixboot-systemd-boot-cutover.service" ];
              restartIfChanged = false;
              serviceConfig = {
                Type = "oneshot";
                RemainAfterExit = true;
              };
              script = retireLimineScript;
            };
          })
        ]))
      ];
    }
  ]);
}
