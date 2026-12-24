# SPDX-License-Identifier: MIT OR Apache-2.0
{
  description = "nixboot - one declarative boot stance per host: firmware handoff through to switch-root";

  inputs = {
    # Used by `checks` and `packages` only. The module itself takes `pkgs` from the consuming
    # evaluation and never references this input, so a consumer that does not follow it pays
    # no second nixpkgs.
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs =
    { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems f;
      pkgsFor = system: nixpkgs.legacyPackages.${system};
    in
    {
      nixosModules = {
        # Three files, one option namespace: modules/extra-entries.nix adds
        # nixboot.extraEntries.* alongside modules/nixboot.nix's own option
        # tree, the same "reads options it does not declare" composition
        # this module uses for the OPTIONAL boot.lanzaboote.* backend (see the
        # "OPTIONAL BACKEND" note in modules/nixboot.nix) -- here between
        # two files of the SAME flake rather than across flakes, so both are
        # always composed together.
        nixboot = {
          imports = [
            ./modules/nixboot.nix
            ./modules/extra-entries.nix
            ./modules/image-artifact.nix
            ./modules/lanzaboote-retention.nix
            ./modules/trial.nix
            ./modules/restart-deadline.nix
            ./modules/shutdown-swap.nix
          ];
        };
        # The way back for a new system on systemd-boot or Limine (nixboot.trial.*), alone.
        trial = ./modules/trial.nix;
        # A restart that hangs ends in a reset (nixboot.restartDeadline.*), alone.
        restartDeadline = ./modules/restart-deadline.nix;
        # Swap stays on until every process has ended (nixboot.shutdown.keepSwap), alone.
        shutdownSwap = ./modules/shutdown-swap.nix;
        default = self.nixosModules.nixboot;
      };

      # OPTIONAL BACKEND THIS FLAKE DOES NOT PROVIDE: only consumers who set
      # nixboot.loader.program = "lanzaboote" compose the separate lanzaboote
      # flake's own NixOS module (github:nix-community/lanzaboote) into their
      # host alongside this one (an assertion tells them when they forgot) --
      # see the "OPTIONAL BACKEND" note at the top of modules/nixboot.nix. Not
      # listed as an input here on purpose: this module defines boot.lanzaboote.*
      # values only when the host's evaluation declares those options, and
      # never imports that module itself, so nixboot stays usable on hosts that
      # never touch lanzaboote at all, with no lanzaboote entry in their lock.
      # `loader.program = "limine"` needs NO such composition -- limine ships
      # inside nixpkgs itself, see the same header note.

      # system-manager plane (Arch/CachyOS hosts): native systemd-boot plus mkinitcpio UKIs.
      # This is deliberately separate from NixOS `nixboot.loader.*`: the system-manager backend
      # owns a staged native-tool contract, not a NixOS kernel closure or automatic firmware
      # cutover. See modules/system-manager-systemd-boot.nix.
      systemManagerModules = {
        nixboot = ./modules/system-manager-systemd-boot.nix;
        default = self.systemManagerModules.nixboot;
      };

      lib = {
        mkUki = import ./lib/mk-uki.nix;
        mkUkiSigningRequest = import ./lib/mk-uki-signing-request.nix;
        mkUkiSigner = import ./lib/mk-uki-signer.nix;
        mkSignedUkiVerifier = import ./lib/mk-signed-uki-verifier.nix;
        mkPkiArchiveTools = import ./lib/mk-pki-archive-tools.nix;
        mkTpmSshCredential = import ./lib/mk-tpm-ssh-credential.nix;
        mkSystemdBootArtifact = import ./lib/mk-systemd-boot-artifact.nix;
        mkEfiDiskImageVerifier = import ./lib/mk-efi-disk-image-verifier.nix;
        mkEfiDiskImageCheck = import ./lib/mk-efi-disk-image-check.nix;

        # The tests that start virtual machines: every one named *-vm. No CI job starts them; a CI run names them as
        # NOT run (.ci/not-run.sh). By hand, on a machine with /dev/kvm: nix build -L .#NAME
        # The one exception still gates: tpm-ssh-credential-vm.
        checkSets.on-demand = builtins.filter (
          name: nixpkgs.lib.hasSuffix "-vm" name && name != "tpm-ssh-credential-vm"
        ) (builtins.attrNames self.legacyPackages.x86_64-linux);
      };

      packages = forAllSystems (system: {
        pki-archive-tools = self.lib.mkPkiArchiveTools {
          pkgs = pkgsFor system;
        };
      });

      # What `nix flake check` builds, here and in CI: every test below except those on demand. A test that needs a
      # virtual machine and is not named *-vm fails the evaluation, so none starts by accident.
      checks = forAllSystems (
        system:
        builtins.mapAttrs (
          name: check:
          let
            # a NixOS test shows its machines and not the features it needs
            startsVm = check ? nodes || builtins.elem "kvm" (check.requiredSystemFeatures or [ ]);
          in
          if startsVm && name != "tpm-ssh-credential-vm" then
            throw "the check ${name} starts a virtual machine: name it ${name}-vm, so that it runs on demand only"
          else
            check
        ) (removeAttrs self.legacyPackages.${system} self.lib.checkSets.on-demand)
      );

      # Every test by its name. Not under `checks`, because `nix flake check` builds all there is; of this output it
      # builds nothing.
      #
      # Property tests plus sandboxed image and VM checks; no lanzaboote input (the
      # lanzaboote fixtures compose a bare stand-in option module, and the "bare"
      # fixtures compose nothing to prove non-lanzaboote hosts need no such
      # module; limine fixtures need no stand-in at all, since limine ships
      # inside nixpkgs -- see checks/fixtures.nix and checks/default.nix's own
      # header). See checks/default.nix's own header, and checks/system-
      # manager.nix for the separate `lib.evalModules` stub-eval suite
      # covering the native systemd-boot backend (the same technique
      # nixarch's own checks/default.nix uses for its system-manager
      # modules, since no real system-manager flake input is worth pulling
      # in just to prove an option surface renders correctly).
      legacyPackages = forAllSystems (
        system:
        (import ./checks {
          pkgs = pkgsFor system;
          inherit nixpkgs system;
          nixbootModule = self.nixosModules.nixboot;
        })
        // (import ./checks/system-manager.nix {
          pkgs = pkgsFor system;
        })
        // (import ./checks/image-artifact.nix {
          pkgs = pkgsFor system;
          inherit (self.lib) mkSystemdBootArtifact mkEfiDiskImageVerifier mkEfiDiskImageCheck;
        })
        // {
          image-disk = import ./checks/image-disk.nix {
            pkgs = pkgsFor system;
            inherit nixpkgs system;
            nixbootModule = self.nixosModules.nixboot;
          };
          # Cross-plane runtime helper: both NixOS and system-manager hosts can maintain the
          # same systemd-stub credential without baking a device identity into a rescue image.
          tpm-ssh-credential-maintainer = self.lib.mkTpmSshCredential {
            pkgs = pkgsFor system;
          };
          restart-deadline-vm = import ./checks/restart-deadline.nix {
            pkgs = pkgsFor system;
            restartDeadlineModule = self.nixosModules.restartDeadline;
          };
          shutdown-swap-vm = import ./checks/shutdown-swap.nix {
            pkgs = pkgsFor system;
            shutdownSwapModule = self.nixosModules.shutdownSwap;
          };
          boot-trial-vm = import ./checks/boot-trial.nix {
            pkgs = pkgsFor system;
            inherit nixpkgs system;
            trialModule = self.nixosModules.trial;
          };
          boot-trial-kexec-vm = import ./checks/boot-trial-kexec.nix {
            pkgs = pkgsFor system;
            inherit nixpkgs system;
            nixbootModule = self.nixosModules.nixboot;
          };
          limine-read-back = import ./checks/limine-read-back.nix {
            pkgs = pkgsFor system;
            inherit nixpkgs system;
          };
          tpm-ssh-credential-vm = import ./checks/tpm-ssh-credential.nix {
            pkgs = pkgsFor system;
            inherit (self.lib) mkTpmSshCredential;
          };
          two-phase-uki-signing = import ./checks/uki-signing.nix {
            pkgs = pkgsFor system;
            inherit (self.lib)
              mkUki
              mkUkiSigningRequest
              mkUkiSigner
              mkSignedUkiVerifier
              ;
          };
          pki-archive-tools = import ./checks/pki-archive-tools.nix {
            pkgs = pkgsFor system;
            inherit (self.lib) mkPkiArchiveTools;
          };
          secure-boot-uki-vm = import ./checks/secure-boot-uki.nix {
            pkgs = pkgsFor system;
            inherit (self.lib)
              mkUki
              mkUkiSigningRequest
              mkUkiSigner
              mkSignedUkiVerifier
              ;
          };
        }
      );

      formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.nixfmt-rfc-style);
    };
}
