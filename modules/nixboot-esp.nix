# SPDX-License-Identifier: MIT OR Apache-2.0
# modules/nixboot-esp.nix -- the declared shape of the ESP and its retention.
#
# Composed into modules/nixboot.nix via `imports` (same `options.nixboot`
# namespace). Owns `esp.*` (assert/verify only -- nixboot never partitions,
# formats, or mounts anything), `generations.*`, and `bootCounting.*`, plus
# the lanzaboote boot-counting wiring. The ESP projection facts
# (`espSourcePart` device defaults) come from lib/boot-facts.nix.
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
  inherit (facts) espSourcePart;
in
{
  options.nixboot = {
    # 5-partition medium with a 2-partition one, destroying three rescue slots and a vault,
    # with every declaration still looking locally correct.
    #
    # So byLabel and capacityMiB now DEFAULT to whatever nixstorage's layout declares for
    # this host's ESP, read DEFENSIVELY (`config.nixstorage.layout … or null`) exactly as
    # nixstorage itself reads nixiam -- so importing nixboot without nixstorage keeps
    # working, and a host that carves its medium elsewhere can still state these by hand.
    # nixboot does not import nixstorage and never will; it only reads a value if one is
    # there. The direction is fixed: BOOT reads STORAGE, never the reverse.
    esp = {
      mountPoint = lib.mkOption {
        type = lib.types.str;
        default = "/boot";
        description = "Where is the ESP mounted? nixboot never mounts it -- this is only the path its own units and nixboot-verify read.";
      };

      fromLayout = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "nixnas-stick";
        description = ''
          Name of the `nixstorage.layout.images.<name>` describing the medium this host's
          ESP lives on. When set, `byLabel` and `capacityMiB` default to whatever that
          layout declares for its `esp`-role partition, instead of being restated here.

          Which image describes THIS host cannot be inferred -- a host may declare several
          (its own stick, plus another machine's rescue medium it builds images for) -- so
          it is named rather than guessed.

          Leave null on a host whose medium is carved by something other than nixstorage;
          the two options below then behave exactly as before. nixboot never imports
          nixstorage and reads it defensively, so this is inert if nixstorage is absent.
        '';
      };

      byLabel = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        # Derived from the layout when esp.fromLayout names one -- see the block header.
        default = if espSourcePart == null then null else (espSourcePart.espLabel or null);
        defaultText = lib.literalExpression "the esp partition's espLabel from esp.fromLayout, else null";
        description = "Which FAT label must the filesystem at esp.mountPoint carry? Assert/verify only -- never used to mount anything. On a host whose ESP is not placed by disko (e.g. the appliance MAIN never runs disko), any other FAT volume labelled the same is a boot-time coin flip nixboot-verify exists to catch.";
      };

      capacityMiB = lib.mkOption {
        type = lib.types.nullOr lib.types.ints.positive;
        default = if espSourcePart == null then null else (espSourcePart.sizeMiB or null);
        defaultText = lib.literalExpression "the esp partition's sizeMiB from esp.fromLayout, else null";
        description = "How large is this ESP partition, so nixboot can warn before it overflows? Runtime usage is read from the mounted filesystem, while declared geometry is checked against the mounted block device: a formatted FAT filesystem is normally slightly smaller than its partition. Declared, never enforced -- resizing an ESP is an image reprovision, not something a deploy can do, so nixboot only ever warns loudly and lets a human schedule the reprovision.";
      };

      foreignPaths = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Which paths on this ESP, relative to esp.mountPoint, belong to someone else and must never be touched or garbage-collected by nixboot or its loader? For example a vendor firmware-update capsule tree, fwupd's own loader entry, or a rescue-media directory. nixboot-verify checks each one still exists.";
      };
    };
    ## ── Generations / rollback ──────────────────────────────────────────────
    generations.keep = lib.mkOption {
      type = lib.types.ints.positive;
      default = 8;
      description = ''
        How many normal systems stay bootable from the menu. With the stock
        loader path this is the raw loader limit. A host that enables
        generations.capacity instead gets exactly this many entries selected
        as the running generation plus the newest alternatives, so a long
        uptime cannot silently evict its own booted entry.
      '';
    };

    generations.capacity = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Use NixBoot's capacity-accounted Lanzaboote retention path. Before
          each install it retains the booted generation plus the newest
          alternatives within generations.keep, removes only unreferenced
          Lanzaboote artifacts, then requires reserveMiB free before writing.
          This is for a small ESP where stock Lanzaboote's post-install GC can
          otherwise run out of space before it gets a chance to collect.
        '';
      };

      generationMiB = lib.mkOption {
        type = lib.types.ints.positive;
        default = 64;
        description = "Worst-case ESP budget per retained normal Lanzaboote generation, including its initrd, kernel and signed stub.";
      };

      reserveMiB = lib.mkOption {
        type = lib.types.ints.positive;
        default = 64;
        description = "Free ESP space that must remain available for a new Lanzaboote artifact and FAT metadata after pre-install collection.";
      };

      fixedMiB = lib.mkOption {
        type = lib.types.ints.positive;
        default = 32;
        description = "Declared ESP budget for the primary loader, credentials and fixed boot metadata, excluding normal and extra UKIs.";
      };

      extraReservedMiB = lib.mkOption {
        type = lib.types.ints.unsigned;
        default = 0;
        description = "Additional declared ESP budget for protected UKIs maintained outside nixboot.extraEntries, such as a runtime-built rescue entry.";
      };

      lanzabootePackage = lib.mkOption {
        type = lib.types.nullOr lib.types.package;
        default = null;
        description = ''
          Exact upstream `lzbt` package from the Lanzaboote flake composed by
          this host. Required when capacity retention is enabled. Lanzaboote
          deliberately supplies this tool itself rather than through nixpkgs;
          taking it explicitly keeps the installer, signing stub, and module
          on the same pinned upstream release.
        '';
      };
    };
    bootCounting.tries = lib.mkOption {
      type = lib.types.nullOr lib.types.ints.positive;
      default = null;
      description = ''
        How many boots does a fresh generation get before the loader
        judges it bad and falls back to the previous one? null = no
        counting. This is a lanzaboote-stub-only mechanism (the stub is
        what decrements the `+N` suffix and hands off to
        systemd-bless-boot / boot-complete.target) -- ASSERTED to require
        `loader.program = "lanzaboote"` rather than silently doing
        nothing on any other loader, which is exactly the kind of "setting
        requested, quietly not applied" bug this whole module exists to
        stop turning up as an unexplained gap.
      '';
    };
  };
  config = lib.mkIf cfg.enable (lib.mkMerge [
    # Boot counting is a lanzaboote-stub mechanism: written only with the optional lanzaboote
    # module composed (bootCounting.tries asserts loader.program = "lanzaboote", which asserts
    # that composition -- modules/nixboot.nix).
    (lzbt.writes {
      bootCounting.initialTries = lib.mkIf (cfg.bootCounting.tries != null) (
        lib.mkOverride 500 cfg.bootCounting.tries
      );
    })
    (lib.optionalAttrs (options.boot.loader.systemd-boot ? bootCounting) {
      boot.loader.systemd-boot.bootCounting =
        lib.mkIf (cfg.bootCounting.tries != null && cfg.loader.program == "systemd-boot")
          {
            enable = true;
            tries = lib.mkOverride 500 cfg.bootCounting.tries;
          };
    })
    {
          # ── secureBoot.pkiBundle / keySource actually reach lanzaboote's own knobs ──
          # THE GAP THIS CLOSES: every OTHER piece of this module that touches Secure Boot keys
          # (sbctlCompat's /etc/sbctl/sbctl.conf, nixboot-enroll-sb, tools.sbctl's default,
          # extraEntries.*.sign.pkiBundle's own default) reads `cfg.secureBoot.pkiBundle` as THE
          # bundle location -- but until this write existed, lanzaboote's OWN `lzbt install` hook
          # (the thing that actually SIGNS every UKI) was never told about it and would fall back to
          # ITS OWN default key location instead, completely decoupled from every other piece of
          # this module that assumes `cfg.secureBoot.pkiBundle` is where the real keys live. A host
          # setting `secureBoot.pkiBundle` got a config file, an enrollment tool, and a signing
          # default that all agreed with each other and NONE of which lanzaboote itself ever read --
          # `secureBoot.enable = true` would build, boot, and PRODUCE UKIs, just never verify them
          # against the keys the rest of this module thought were in charge. `keySource` had the same
          # problem: declared, described in prose, never once read -- see `keySource`'s own option doc.
    }
  ]);
}
