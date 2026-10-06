# SPDX-License-Identifier: MIT OR Apache-2.0
{
  pkgs,
  nixpkgs,
  system,
  nixbootModule,
}:
let
  inherit
    (import ./fixtures.nix {
      inherit
        pkgs
        nixpkgs
        system
        nixbootModule
        ;
    })
    evalFor
    ;
  lib = pkgs.lib;
  cfg = evalFor {
    networking.hostName = "image-bake-test";
    nixboot.loader.program = "systemd-boot";
    nixboot.loader.efiVariables = "removable";
    nixboot.imageArtifact = {
      enable = true;
      deviceClass = "nixvps";
      disk = {
        enable = true;
        rootSize = "1G";
        imageSize = "10G";
      };
    };
    fileSystems."/" = {
      device = lib.mkForce "/dev/disk/by-label/disk-root-root";
      fsType = lib.mkForce "btrfs";
      options = [ "subvol=@root" ];
    };
    fileSystems."/nix" = {
      device = "/dev/disk/by-label/disk-root-root";
      fsType = "btrfs";
      options = [ "subvol=@nix" ];
    };
    fileSystems."/var/log" = {
      device = "/dev/disk/by-label/disk-root-root";
      fsType = "btrfs";
      options = [ "subvol=@log" ];
    };
    fileSystems."/boot" = {
      device = "/dev/disk/by-label/disk-root-ESP";
      fsType = "vfat";
    };
  };
  root = cfg.image.repart.partitions."20-root";
  esp = cfg.image.repart.partitions."10-esp";
in
assert cfg.image.repart.imageSize == "10G";
assert cfg.image.repart.sectorSize == 512;
assert esp.repartConfig.SizeMinBytes == "512M";
assert esp.repartConfig.SizeMaxBytes == "512M";
assert esp.contents."/".source == cfg.system.build.nixbootBootArtifact;
assert root.nixStorePrefix == "/@nix/store";
assert
  root.repartConfig.Subvolumes == [
    "/@root"
    "/@nix"
    "/@log"
  ];
assert root.repartConfig.DefaultSubvolume == "/@root";
assert root.repartConfig.SizeMinBytes == "1G";
assert root.contents ? "/@nix/var/nix/db/db.sqlite";
assert root.contents ? "/@nix/var/nix/db/schema";
assert root.contents ? "/@nix/var/nix/profiles";
assert lib.hasInfix "--check-validity" cfg.systemd.services.nixvps-store-registration.script;
import ../lib/mk-efi-disk-image-check.nix {
  inherit pkgs;
  name = "image-bake-test";
  image = "${cfg.system.build.image}/image-bake-test.raw";
  espTree = cfg.system.build.nixbootBootArtifact;
  bootArtifactManifest = "${cfg.system.build.nixbootBootArtifactManifest}/nixboot-boot-artifact.json";
  sectorSize = 512;
  espPartitionLabel = "disk-root-ESP";
  requiredPartitions = [
    {
      label = "disk-root-ESP";
      typeGuid = "C12A7328-F81F-11D2-BA4B-00A0C93EC93B";
      fsType = "vfat";
    }
    {
      label = "disk-root-root";
      typeGuid = "0FC63DAF-8483-4772-8E79-3D69D8477DE4";
      fsType = "btrfs";
    }
  ];
  rootPathProjection = {
    partitionLabel = "disk-root-root";
    runtimePrefix = "/nix/store";
    imagePrefix = "/@nix/store";
    btrfsSubvolume = "@nix";
  };
}
