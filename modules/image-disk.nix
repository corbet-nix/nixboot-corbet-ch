# SPDX-License-Identifier: MIT OR Apache-2.0
# Optional complete disk assembly for the existing offline boot artifact.
# Geometry and root payload belong to this adapter; firmware files have one owner.
{
  config,
  lib,
  pkgs,
  modulesPath,
  ...
}:
let
  cfg = config.nixboot.imageArtifact.disk;
  toplevel = config.system.build.toplevel;
  nixStorePrefix = "/@nix/store";
  imageNixStateDir = "/@nix/var/nix";
  closure = pkgs.closureInfo { rootPaths = [ toplevel ]; };
  nixState = import ../lib/mk-image-nix-state.nix {
    inherit
      config
      pkgs
      cfg
      toplevel
      closure
      ;
  };
  espTree = config.system.build.nixbootBootArtifact;
in
{
  imports = [
    (modulesPath + "/image/repart.nix")
    ./image-store-registration.nix
  ];
  options.nixboot.imageArtifact.disk = {
    enable = lib.mkEnableOption "baking a bootable disk image for this system with systemd-repart";

    imageName = lib.mkOption {
      type = lib.types.str;
      default = config.networking.hostName;
      defaultText = lib.literalExpression "config.networking.hostName";
      description = ''
        Base name of the built image file (`<imageName>.raw` or
        `<imageName>.raw.zst`, per `format`). Purely a filename; carries no
        other meaning.
      '';
    };

    format = lib.mkOption {
      type = lib.types.enum [
        "raw"
        "raw.zst"
      ];
      default = "raw";
      description = ''
        Output format of the built image.

        `"raw"` is the uncompressed disk image, byte-for-byte what a real
        disk should contain — the right choice when you `dd` it directly
        onto a target disk, or your provider's upload path accepts raw disk
        images directly.

        `"raw.zst"` is the same image compressed with zstd as a separate
        build output — worth it when the transfer/upload path is the
        bottleneck (a NixOS closure compresses well) and something on the
        receiving end decompresses it (or accepts a compressed custom-image
        upload directly). It is still a raw disk image once decompressed —
        this is transport compression, not a different disk format.
      '';
    };

    compressionAlgorithm = lib.mkOption {
      type = lib.types.enum [
        "zstd"
        "xz"
        "zstd-seekable"
      ];
      default = "zstd";
      description = ''
        Compression algorithm used when `format = "raw.zst"`. Ignored
        otherwise. `zstd` is the fastest to both produce and later
        decompress; `xz` compresses smaller at the cost of more CPU time on
        both ends; `zstd-seekable` trades a little ratio for being seekable
        (useful if something needs to read the compressed image back
        partition-by-partition rather than as one decompress-then-use blob).
      '';
    };

    sectorSize = lib.mkOption {
      type = lib.types.ints.positive;
      default = 512;
      example = 4096;
      description = ''
        Sector size of the produced disk image, in bytes (must be a power of
        two between 512 and 4096). 512 is the safe default for UEFI/OVMF boot
        across virtually every hypervisor and cloud disk backend; raise it
        only if your specific provider's disk backend requires 4096 and you
        have confirmed the image still boots that way.
      '';
    };

    imageSize = lib.mkOption {
      type = lib.types.nullOr (lib.types.strMatching "^([0-9]+[KMGTP]?|auto)$");
      default = null;
      example = "10G";
      description = ''
        Total size of the produced disk image, passed straight through to
        `image.repart.imageSize` (a `systemd-repart` size string: bytes with
        an optional K/M/G/T suffix, or `"auto"`).

        Left `null` (the default) leaves `image.repart.imageSize` at ITS OWN
        default, `"auto"` -- systemd-repart sizes the image to the minimum
        needed to hold the declared partitions, and the root filesystem then
        grows to fill whatever real disk it lands on at first boot (see the
        module header).

        Set this explicitly when the image must come out at a FIXED size up
        front instead -- e.g. because it is `dd`'d byte-for-byte onto a
        target disk of that exact size and nothing at boot performs a
        partition-table grow, so the baked image size IS the final disk
        layout.
      '';
    };

    espSize = lib.mkOption {
      type = lib.types.str;
      default = "512M";
      example = "256M";
      description = ''
        Fixed size of the ESP (`systemd-repart` size string: bytes with an
        optional K/M/G/T suffix). Used as both the minimum and maximum size —
        the ESP does not grow at runtime, so make it generously bigger than
        the systemd-boot binary + one kernel/initrd pair if you expect to
        keep multiple kernel generations on it later.
      '';
    };

    rootSize = lib.mkOption {
      type = lib.types.str;
      default = "2G";
      example = "4G";
      description = ''
        Minimum size of the root partition at bake time (`SizeMinBytes`,
        `systemd-repart` size string). This is a FLOOR, not a cap: if the
        toplevel's actual closure needs more room than this, `systemd-repart`
        makes the partition bigger regardless. It is also not the final size
        on real hardware — the root filesystem auto-grows to fill the real
        disk on first boot (see the module header); this only needs to be
        big enough to hold the baked closure.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.nixboot.imageArtifact.enable;
        message = "nixboot.imageArtifact.disk requires the checked boot artifact to be enabled";
      }
    ];
    image.repart = lib.mkMerge [
      {
        enable = true;
        name = cfg.imageName;
        sectorSize = cfg.sectorSize;

        compression = {
          enable = cfg.format == "raw.zst";
          algorithm = cfg.compressionAlgorithm;
        };

        partitions = {
          "10-esp" = {
            contents."/".source = espTree;
            repartConfig = {
              Type = "esp";
              Format = "vfat";
              Label = "disk-root-ESP";
              SizeMinBytes = cfg.espSize;
              SizeMaxBytes = cfg.espSize;
            };
          };

          "20-root" = {
            storePaths = [ toplevel ];
            # @nix is mounted at /nix at runtime, so the store must live in the
            # @nix subvolume at `store/` (-> /nix/store). nixStorePrefix
            # REPLACES the default `/nix/store`, so it must be `/@nix/store` —
            # NOT `/@nix/nix/store` (which would put the store at
            # /nix/nix/store and make `init=` above unresolvable: a silent
            # early-boot hang with no serial output to explain it).
            inherit nixStorePrefix;

            # Nix's state next to the store it describes — see "Nix state" in
            # the let block above for why an image without this is bootable and
            # undeployable.
            #
            # The two database files are listed individually rather than as one
            # `<subvolume>/var/nix/db` directory copy, because systemd-repart creates
            # the PARENT of a copied file with mode 0755 while a copied
            # DIRECTORY inherits its source's mode — and a source in the Nix
            # store is 0555 by construction. Listing the files gets
            # /nix/var/nix/db right for free.
            #
            # The profile, in contrast, MUST be copied as a directory:
            # systemd-repart resolves a `contents` source through symlinks, so
            # naming `profiles/system` directly would resolve to the toplevel
            # and copy the entire system closure a second time, as a directory,
            # where a symlink belongs. Copying the enclosing directory keeps
            # both links as links.
            contents = {
              "${imageNixStateDir}/db/db.sqlite".source = "${nixState}/db/db.sqlite";
              "${imageNixStateDir}/db/schema".source = "${nixState}/db/schema";
              "${imageNixStateDir}/profiles".source = "${nixState}/profiles";
            };
            repartConfig = {
              # `Type = "linux-generic"` sets the root-<arch> partition type
              # GUID plus the GPT "grow this filesystem" attribute (bit 59) —
              # this is what makes the root filesystem auto-expand to the real
              # disk's size on first boot. It does not affect how partitions
              # are found at runtime (that happens by partition LABEL).
              Type = "linux-generic";
              Format = "btrfs";
              Label = "disk-root-root";
              Subvolumes = [
                "/@root"
                "/@nix"
                "/@log"
              ];
              MakeDirectories = [
                "/@root"
                "/@nix"
                "/@log"
              ];
              DefaultSubvolume = "/@root";
              SizeMinBytes = cfg.rootSize;
            };
          };
        };
      }
      (lib.optionalAttrs (cfg.imageSize != null) {
        imageSize = cfg.imageSize;
      })
    ];

  };
}
