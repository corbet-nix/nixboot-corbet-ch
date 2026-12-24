# SPDX-License-Identifier: MIT OR Apache-2.0
{
  pkgs,
  nixpkgs,
  system,
  nixbootModule,
}:
let
  lib = pkgs.lib;
  retentionSource = builtins.readFile ../modules/lanzaboote-retention.nix;
  # Source-text coverage follows the module split: the enrollment invocation
  # moved with its builder into lib/mk-enroll-sb.nix (called by
  # modules/nixboot-secure.nix), so the guard reads every file that can carry
  # it -- not just the thin composer.
  nixbootSource =
    builtins.readFile ../modules/nixboot.nix
    + builtins.readFile ../modules/nixboot-secure.nix
    + builtins.readFile ../lib/mk-enroll-sb.nix;

  # A stand-in system.build.toplevel: only its SHAPE matters here (the four paths
  # extra-entries.nix's maintainer script references), never its actual bootability --
  # these are eval/build-level tests, not VM tests.
  fakeToplevel = pkgs.runCommand "fake-toplevel" { } ''
    mkdir -p $out
    : > $out/kernel
    : > $out/initrd
    : > $out/init
    printf 'console=ttyS0\n' > $out/kernel-params
  '';

  # lanzaboote is nixboot's OPTIONAL backend (see the "OPTIONAL BACKEND" header
  # note in modules/nixboot.nix and lib/lanzaboote-guard.nix): nixboot writes
  # `boot.lanzaboote.*` only when the host composed the real lanzaboote flake
  # module, and asserts that composition when loader.program = "lanzaboote".
  # This flake deliberately does not carry lanzaboote as an input (see
  # flake.nix), so the fixtures that DO compose it use just enough of that
  # option surface -- a bare stand-in, never the real stub/signing behavior.
  # `evalFor` composes it (the lanzaboote fixtures need it); `evalForBare`
  # composes nothing, which is what every non-lanzaboote consumer looks like.
  fakeLanzabooteModule = { lib, ... }: {
    options.boot.lanzaboote = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
      };
      pkiBundle = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
      };
      bootCounting.initialTries = lib.mkOption {
        type = lib.types.nullOr lib.types.int;
        default = null;
      };
      package = lib.mkOption {
        type = lib.types.package;
        default = pkgs.lzbt;
      };
      # autoGenerateKeys.enable: added alongside pkiBundle/keySource actually reaching
      # boot.lanzaboote.* (modules/nixboot.nix) -- see the secureBoot fixtures below.
      autoGenerateKeys.enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
      };
    };
  };

  # Full evaluation (config, options, ...) over an explicit list of optional backend modules.
  evalFullWith =
    backendModules: extraConfig:
    (import (nixpkgs + "/nixos/lib/eval-config.nix") {
      inherit system;
      modules = [
        nixbootModule
      ]
      ++ backendModules
      ++ [
        {
          nixboot.enable = true;
          # loader.program has NO default by design (nixboot.nix's own
          # header note: guessing it wrong is an outage) -- every enabled
          # fixture needs SOME value for the mkIf conditions that read it to
          # even evaluate, so this default gives every fixture below one for
          # free (mkDefault, so any fixture overriding it -- e.g.
          # cfg-signed-decoupled's "systemd-boot" -- wins cleanly, no
          # conflicting-definition error).
          nixboot.loader.program = lib.mkDefault "none";
        }
        extraConfig
        {
          boot.loader.grub.enable = false;
          fileSystems."/" = {
            device = "none";
            fsType = "tmpfs";
          };
          system.stateVersion = "25.05";
        }
      ];
    });

  evalFor = extraConfig: (evalFullWith [ fakeLanzabooteModule ] extraConfig).config;

  # A consumer that composed NO optional backend module (no lanzaboote): the shape of every
  # host on systemd-boot, limine or none. Returns the whole evaluation so a check can look at
  # `options` as well as `config`.
  evalForBare = extraConfig: evalFullWith [ ] extraConfig;

  # nixpkgs REMOVED `boot.initrd.systemd.enable` (the scripted initrd is gone; the systemd
  # initrd is the only one). A removed option is still declared, but with `visible = false`
  # and an `apply` that throws when the value is forced -- so a fixture may only SET it while
  # it is still visible. Reading the option's own `visible` flag forces neither the apply nor
  # `config`; `or true` keeps the guard conservative if the option ever disappears entirely.
  systemdInitrdOptionPresent = (evalForBare { }).options.boot.initrd.systemd.enable.visible or true;

  # The conditional definition the fixtures below use instead of a bare
  # `boot.initrd.systemd.enable = true`: on a pin where the option is gone there is nothing
  # to turn on, because the systemd initrd is the only initrd.
  systemdInitrdOn = lib.optionalAttrs systemdInitrdOptionPresent {
    boot.initrd.systemd.enable = true;
  };

  # NixOS's real assertion enforcement lives at system.build.toplevel (lib.asserts wraps it
  # in a throw); reading config.assertions is passive and proves nothing on its own.
  evalFailsBuild =
    extraConfig:
    !(builtins.tryEval (builtins.seq (evalFor extraConfig).system.build.toplevel.drvPath true)).success;

  evalBareFailsBuild =
    extraConfig:
    !(builtins.tryEval (builtins.seq (evalForBare extraConfig).config.system.build.toplevel.drvPath true))
    .success;

  # The messages of the assertions that FAILED in a bare evaluation. Reading them proves the
  # evaluation got as far as the assertion list -- i.e. the failure is nixboot's own refusal,
  # not an "option does not exist" evaluation error from an undeclared boot.lanzaboote.*.
  bareFailedAssertionMessages =
    extraConfig:
    map (a: a.message) (lib.filter (a: !a.assertion) (evalForBare extraConfig).config.assertions);

  check = name: ok: detail: { inherit name ok detail; };

  # Package derivations render to their store path's basename in a `path` list, not a
  # human-readable name -- used only to make a failing check's `detail` line legible.
  pathNames =
    cfg: map (p: p.pname or p.name or (builtins.toString p)) cfg.systemd.services.nixboot-verify.path;

  # ── Fixture 1: the minimal working case -- no primary chain owned at all. ──
  # loader.program = "none" is exactly nixrescue's own described scenario: an ESP nixboot
  # does not own, adding ONE unsigned entry.
  cfg-none-unsigned = evalFor {
    nixboot.extraEntries.rescue = {
      toplevel = fakeToplevel;
      espFileName = "myhost-rescue.efi";
    };
  };

  # ── Fixture 2: signing decoupled from BOTH loader.program AND secureBoot.enable. ──
  # loader.program = "systemd-boot" (not lanzaboote) => secureBoot.enable is necessarily
  # false (it asserts loader.program == "lanzaboote") -- yet a SIGNED entry still builds,
  # because sign.pkiBundle is its own independent fact, not derived from secureBoot.enable.
  cfg-signed-decoupled = evalFor {
    nixboot.loader.program = "systemd-boot";
    nixboot.loader.efiVariables = "removable";
    nixboot.extraEntries.bmc = {
      toplevel = fakeToplevel;
      espFileName = "myhost-bmc.efi";
      sign.enable = true;
      sign.pkiBundle = "/var/lib/myhost-extra-entries-pki";
      bootEntry.enable = true;
    };
  };

  # ── Fixture 3: system.build.extraEntryMaintainers is exposed even when nixboot itself is
  # disabled -- the same "CI can build and shellcheck it regardless" contract the source
  # rescue-maintenance module states for its own maintainer script.
  cfg-disabled-still-exposes-maintainer = evalFor {
    nixboot.enable = lib.mkForce false;
    nixboot.extraEntries.rescue = {
      toplevel = fakeToplevel;
      espFileName = "myhost-rescue.efi";
    };
  };

  # ── Fixture 4: media.usb.enable works with nixboot.enable FORCED OFF -- the same
  # "usable without adopting this module's whole boot stance" shape fixture 3 already
  # proves for extraEntries, here for the other knob in this file with that shape (B17).
  cfg-media-usb-standalone = evalFor {
    nixboot.enable = lib.mkForce false;
    nixboot.media.usb.enable = true;
  };

  # ── Fixture 5: media.usb.enable=true alongside the "write" NVRAM stance it warns
  # about (needs cfg.enable, since loader.efiVariables is only ever read there).
  cfg-media-usb-mismatched-efi = evalFor {
    nixboot.loader.program = "systemd-boot";
    nixboot.loader.efiVariables = "write";
    nixboot.media.usb.enable = true;
  };

  # ── Fixture 6: same, but the loader stance the warning wants -- no warning expected.
  cfg-media-usb-removable = evalFor {
    nixboot.loader.program = "systemd-boot";
    nixboot.loader.efiVariables = "removable";
    nixboot.media.usb.enable = true;
  };

  # ── Fixture 7: limine -- the third loader.program value. No fake stand-in module needed
  # (unlike lanzaboote): `boot.loader.limine` ships inside nixpkgs itself, so `evalFor`'s real
  # nixpkgs already provides it. Exercises the options that DO carry over (editor,
  # generations.keep, efiVariables) with efiVariables = "removable" -- limine's own
  # `efiInstallAsRemovable` default reads `!canTouchEfiVariables`, so this also proves that
  # cross-option default resolves correctly through nixboot's write.
  cfg-limine = evalFor {
    nixboot.loader.program = "limine";
    nixboot.loader.editor = true;
    nixboot.loader.efiVariables = "removable";
    nixboot.generations.keep = 12;
  };

  # ── Fixture 8: limine with efiVariables = "write" -- canTouchEfiVariables flips, and
  # limine's own efiInstallAsRemovable default (unwritten by nixboot) should flip with it.
  cfg-limine-write = evalFor {
    nixboot.loader.program = "limine";
    nixboot.loader.efiVariables = "write";
  };

  # ── Fixture 9: proves nixboot genuinely does not write `boot.loader.systemd-boot.editor`
  # under limine -- see the "limine/does-not-touch-systemd-boot-editor" check's own comment for
  # why a plain value comparison can't tell this apart from NixOS' own systemd-boot default.
  cfg-limine-editor-isolation = evalFor {
    nixboot.loader.program = "limine";
    nixboot.loader.editor = true;
    nixboot.loader.efiVariables = "removable";
    boot.loader.systemd-boot.editor = lib.mkDefault false;
  };

  # ── Fixture 10: limine hybrid BIOS + UEFI. The host-level `mkDefault false` races nixboot's
  # `mkOverride 500` writes: nixpkgs' own biosSupport default is `!efiSupport`, and a profile may
  # set either to a default, so only a correct override priority keeps the hybrid intact.
  cfg-limine-hybrid = evalFor {
    nixboot.loader.program = "limine";
    nixboot.loader.efiVariables = "removable";
    nixboot.loader.biosDevice = "/dev/sda";
    nixboot.loader.biosPartitionIndex = 1;
    boot.loader.limine.biosSupport = lib.mkDefault false;
    boot.loader.limine.efiSupport = lib.mkDefault false;
  };

  # ── Fixture 11: limine with enforced file checksums. The host-level `mkDefault` values race
  # nixboot's `mkOverride 500` writes (a profile may well pin either boolean the other way), so
  # this only stays green while nixboot's writes really win.
  cfg-limine-checksums-enforce = evalFor {
    nixboot.loader.program = "limine";
    nixboot.loader.efiVariables = "removable";
    nixboot.loader.fileChecksums = "enforce";
    boot.loader.limine.validateChecksums = lib.mkDefault false;
    boot.loader.limine.panicOnChecksumMismatch = lib.mkDefault false;
  };

  # ── Offline image artifact: the module derives its payload from this exact
  # evaluated NixOS system and turns on the bootctl reconciliation that an ESP
  # assembled outside a running system necessarily needs. ──────────────────
  cfg-image-artifact = evalFor {
    networking.hostName = "must-not-enter-artifact-name";
    nixboot.loader.program = "systemd-boot";
    nixboot.loader.efiVariables = "removable";
    nixboot.imageArtifact = {
      enable = true;
      deviceClass = "nixvps";
    };
  };

  cfg-image-artifact-write = evalFor {
    nixboot.loader.program = "systemd-boot";
    nixboot.loader.efiVariables = "write";
    nixboot.imageArtifact = {
      enable = true;
      deviceClass = "nixvps";
    };
  };

  # ── secureBoot.pkiBundle / keySource actually reaching boot.lanzaboote.* ──────────────
  # loader.program = "lanzaboote" needs fakeLanzabooteModule's option surface to exist (this
  # flake carries no real lanzaboote input -- see this file's own header), which is exactly why
  # no earlier fixture in this suite used it. These four do, now that fakeLanzabooteModule
  # declares autoGenerateKeys.enable too.
  cfg-sb-stable = evalFor {
    nixboot.loader.program = "lanzaboote";
    nixboot.secureBoot.enable = true;
    nixboot.secureBoot.pkiBundle = "/nix/lanzaboote/pki";
    nixboot.secureBoot.keySource = "stable";
  };

  cfg-sb-autogenerate = evalFor {
    nixboot.loader.program = "lanzaboote";
    nixboot.secureBoot.enable = true;
    nixboot.secureBoot.pkiBundle = "/nix/lanzaboote/pki";
    nixboot.secureBoot.keySource = "autogenerate";
  };

  # Boot counting is deliberately tested on its own fixture: its runtime proof reads
  # systemd-bless-boot, not merely the lanzaboote `initialTries` value it writes. Keeping
  # this separate prevents a Secure Boot fixture from accidentally exercising the wrong
  # branch just because it happens to use the same loader.
  cfg-boot-counting = evalFor {
    nixboot.loader.program = "lanzaboote";
    nixboot.loader.efiVariables = "removable";
    nixboot.bootCounting.tries = 3;
  };

  cfg-capacity-retention = evalFor {
    nixboot.loader.program = "lanzaboote";
    nixboot.esp.capacityMiB = 512;
    nixboot.generations.keep = 4;
    nixboot.generations.capacity = {
      enable = true;
      lanzabootePackage = pkgs.hello;
    };
    nixboot.extraEntries.rescue = {
      toplevel = fakeToplevel;
      espFileName = "myhost-rescue.efi";
      history.keep = 3;
      espCapacityMiB = 50;
    };
  };

  cfg-capacity-retention-one-slot = {
    nixboot.loader.program = "lanzaboote";
    nixboot.esp.capacityMiB = 512;
    nixboot.generations.keep = 1;
    nixboot.generations.capacity = {
      enable = true;
      lanzabootePackage = pkgs.hello;
    };
  };

  # ── remoteUnlock.enable -> tpm_crb/tpm_tis reach the initrd's own module set ───────────
  # A systemd initrd is REQUIRED here: the sealed path writes entirely into
  # boot.initrd.systemd.services.*, which the classic initrd builder never renders (nixpkgs
  # has since removed that builder AND the `boot.initrd.systemd.enable` switch -- see
  # `systemdInitrdOn` above, which sets it only while this nixpkgs still has the option).
  cfg-remoteunlock-tpm2 = evalFor (
    {
      nixboot.remoteUnlock.enable = true;
      nixboot.remoteUnlock.authorizedKeys = [ "ssh-ed25519 AAAAfake test@example" ];
      nixboot.secureBoot.enable = true;
      nixboot.loader.program = "lanzaboote";
      nixboot.secureBoot.pkiBundle = "/nix/lanzaboote/pki";
    }
    // systemdInitrdOn
  );

  # Flip side: disabled remote unlock needs no TPM drivers.
  cfg-remoteunlock-disabled = evalFor { };

  cfg-firmware-tools = evalFor {
    nixboot.enable = true;
    nixboot.firmware = {
      fwupd.enable = true;
      dmidecode.enable = true;
    };
  };

in
{
  inherit
    pkgs
    nixpkgs
    system
    nixbootModule
    lib
    retentionSource
    nixbootSource
    fakeToplevel
    fakeLanzabooteModule
    evalFor
    evalForBare
    systemdInitrdOptionPresent
    systemdInitrdOn
    evalFailsBuild
    evalBareFailsBuild
    bareFailedAssertionMessages
    check
    pathNames
    cfg-none-unsigned
    cfg-signed-decoupled
    cfg-disabled-still-exposes-maintainer
    cfg-media-usb-standalone
    cfg-media-usb-mismatched-efi
    cfg-media-usb-removable
    cfg-limine
    cfg-limine-write
    cfg-limine-editor-isolation
    cfg-limine-hybrid
    cfg-limine-checksums-enforce
    cfg-image-artifact
    cfg-image-artifact-write
    cfg-sb-stable
    cfg-sb-autogenerate
    cfg-boot-counting
    cfg-capacity-retention
    cfg-capacity-retention-one-slot
    cfg-remoteunlock-tpm2
    cfg-remoteunlock-disabled
    cfg-firmware-tools
    ;
}
