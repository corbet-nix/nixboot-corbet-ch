# SPDX-License-Identifier: MIT OR Apache-2.0
# Real property checks plus sandboxed runtime proofs; shared fixtures are plain arguments.
{
  pkgs,
  nixpkgs,
  system,
  nixbootModule,
}:
let
  fixtures = import ./fixtures.nix {
    inherit
      pkgs
      nixpkgs
      system
      nixbootModule
      ;
  };
  inherit (fixtures) lib cfg-image-artifact;
  results = map (file: import file fixtures) [
    ./check-firmware-tools-selects-fwupd-and-dmidecode.nix
    ./check-image-artifact-exposes-checked-tree-and-manifest.nix
    ./check-image-artifact-derives-required-self-heal.nix
    ./check-image-artifact-default-name-is-generic-not-host-derived.nix
    ./check-image-artifact-removable-self-heal-refuses-nvram-writes.nix
    ./check-image-artifact-write-self-heal-repairs-nvram.nix
    ./check-image-artifact-refuses-a-loader-it-does-not-produce.nix
    ./check-image-artifact-refuses-disabled-self-heal.nix
    ./check-none-unsigned-builds-with-no-primary-chain-owned.nix
    ./check-signed-decoupled-builds-with-secureBoot-enable-necessarily-false.nix
    ./check-signed-decoupled-sign-pkiBundle-is-independent-of-secureBoot-pkiBundle.nix
    ./check-sign-pkiBundle-defaults-to-secureBoot-pkiBundle.nix
    ./check-bootEntry-label-defaults-to-attribute-name.nix
    ./check-history-defaults-to-current-only.nix
    ./check-capacity-retention-wraps-lzbt-and-accounts-extra-ukis.nix
    ./check-capacity-retention-rejects-one-slot-budget.nix
    ./check-capacity-retention-preserves-exact-loader-entry.nix
    ./check-capacity-retention-decides-a-loader-esp-mismatch-from-the-live-partition-table.nix
    ./check-timer-drives-it-not-boot.nix
    ./check-timer-persistent-and-daily.nix
    ./check-maintainer-exposed-when-nixboot-disabled.nix
    ./check-no-systemd-wiring-when-nixboot-disabled.nix
    ./check-register-boot-entry-tool-exposed-unconditionally.nix
    ./check-verify-script-mentions-extraEntries.nix
    ./check-verify-script-checks-signature-when-signed.nix
    ./check-verify-script-enhances-foreignPaths-with-integrity-check.nix
    ./check-verify-script-detects-loader-esp-handoff-mismatch.nix
    ./check-verify-script-compares-capacity-with-block-device-not-filesystem.nix
    ./check-verify-script-checks-boot-counting-completion.nix
    ./check-verify-path-includes-util-linux-unconditionally.nix
    ./check-verify-path-excludes-sbctl-and-sbsigntool-when-secureBoot-disabled.nix
    ./check-verify-path-includes-sbctl-and-sbsigntool-when-secureBoot-enabled.nix
    ./check-efitools-stays-off-on-a-secureBoot-host-that-did-not-ask.nix
    ./check-efitools-alone-installs-efitools-alone.nix
    ./check-sbctl-conf-parses-as-json-and-names-the-declared-pkiBundle.nix
    ./check-sbctl-conf-not-written-without-a-pkiBundle.nix
    ./check-sbctl-conf-not-written-for-autogenerate-keys.nix
    ./check-sbctlCompat-absent-tool-warning-fires-when-the-file-is-written.nix
    ./check-sbctlCompat-absent-tool-warning-silent-when-no-file-is-written.nix
    ./check-verify-script-has-a-branch-for-an-unparseable-sbctl-conf.nix
    ./check-verify-script-checks-db-key-material-not-just-installed.nix
    ./check-verify-script-omits-db-key-material-check-without-a-pkiBundle.nix
    ./check-verify-script-reads-sbctl-json-not-the-human-table.nix
    ./check-verify-script-requires-firmware-secure-boot-when-enabled.nix
    ./check-espFileName-nixos-prefix-collision-eval-fails.nix
    ./check-espFileName-must-end-in-efi-eval-fails.nix
    ./check-sign-enable-without-any-pkiBundle-eval-fails.nix
    ./check-duplicate-espFileName-across-entries-eval-fails.nix
    ./check-history-target-collides-with-another-entrys-espFileName-eval-fails.nix
    ./check-capacity-retention-requires-an-extra-entry-budget-eval-fails.nix
    ./check-capacity-retention-requires-the-composed-lanzaboote-package-eval-fails.nix
    ./check-invalid-attribute-name-eval-fails.nix
    ./check-toplevel-required-eval-fails.nix
    ./check-no-entries-declared-no-systemd-units.nix
    ./check-no-entries-declared-verify-script-skips-cleanly.nix
    ./check-media-usb-works-with-nixboot-enable-forced-off.nix
    ./check-media-usb-default-off-adds-nothing.nix
    ./check-media-usb-warns-when-loader-efiVariables-is-write.nix
    ./check-media-usb-no-warning-when-loader-efiVariables-is-removable.nix
    ./check-limine-enable-and-editor-and-generations-keep-render-into-limine-namespace.nix
    ./check-limine-does-not-touch-systemd-boot-editor.nix
    ./check-limine-systemd-boot-enable-stays-at-its-own-default.nix
    ./check-limine-grub-still-forced-off.nix
    ./check-limine-efiVariables-removable-leaves-limine-efiInstallAsRemovable-default-true.nix
    ./check-limine-efiVariables-write-flips-canTouchEfiVariables-and-limine-follows.nix
    ./check-limine-verify-script-checks-limine-conf-path-not-bootctl.nix
    ./check-limine-verify-script-check6-counts-generation-entries-in-limine-conf.nix
    ./check-limine-verify-script-warns-on-config-shadow-trap.nix
    ./check-limine-with-consoleMode-eval-fails.nix
    ./check-limine-with-graceful-eval-fails.nix
    ./check-limine-with-selfHeal-eval-fails.nix
    ./check-limine-with-bootCounting-eval-fails.nix
    ./check-limine-with-secureBoot-eval-fails.nix
    ./check-systemd-boot-with-consoleMode-eval-succeeds.nix
    ./check-limine-clean-eval-succeeds.nix
    ./check-bare-limine-without-lanzaboote-module-eval-succeeds.nix
    ./check-bare-systemd-boot-and-none-without-lanzaboote-module-eval-succeeds.nix
    ./check-bare-consumer-never-declares-or-defines-boot-lanzaboote.nix
    ./check-lanzaboote-without-module-eval-fails-with-compose-assertion.nix
    ./check-lanzaboote-features-without-module-fail-with-compose-assertion.nix
    ./check-composed-lanzaboote-with-other-loader-keeps-enable-false.nix
    ./check-limine-bios-device-renders-hybrid-into-limine-namespace.nix
    ./check-limine-bios-support-stays-off-without-bios-device.nix
    ./check-bios-device-without-limine-eval-fails.nix
    ./check-bios-partition-index-without-bios-device-eval-fails.nix
    ./check-limine-fileChecksums-enforce-pins-both-limine-booleans.nix
    ./check-limine-fileChecksums-warn-and-off-map-to-the-two-booleans.nix
    ./check-limine-fileChecksums-unset-leaves-nixpkgs-defaults.nix
    ./check-fileChecksums-without-limine-eval-fails.nix
    ./check-trial-deadlines-start-the-forced-reset.nix
    ./check-verify-limine-reads-the-menu-back.nix
    ./check-limine-trial-is-started-by-kexec.nix
    ./check-secureboot-pkiBundle-reaches-lanzaboote-stable.nix
    ./check-secureboot-keySource-stable-leaves-autoGenerateKeys-off.nix
    ./check-secureboot-keySource-stable-does-not-touch-generate-sb-keys.nix
    ./check-secureboot-keySource-autogenerate-turns-on-lanzaboote-autoGenerateKeys.nix
    ./check-secureboot-keySource-autogenerate-applies-the-landlock-workaround.nix
    ./check-secureboot-keySource-autogenerate-orders-verification-after-key-generation.nix
    ./check-secureboot-pkiBundle-inert-when-secureBoot-disabled.nix
    ./check-remoteunlock-enable-adds-tpm-driver-modules.nix
    ./check-remoteunlock-first-boot-denies-unpinned-identity.nix
    ./check-remoteunlock-initrd-refuses-a-key-that-was-never-sealed.nix
    ./check-remoteunlock-verify-waits-for-the-seal-service.nix
    ./check-remoteunlock-disabled-means-no-tpm-driver-modules.nix
    ./check-remoteunlock-sealed-without-systemd-initrd-eval-fails.nix
    ./check-remoteunlock-sealed-with-systemd-initrd-eval-succeeds.nix
    ./check-secureboot-nixbootEnrollSb-exposed-unconditionally.nix
    ./check-secureboot-enrollment-resigns-before-firmware-policy-changes.nix
  ];

  failed = builtins.filter (r: !r.ok) results;

  report = lib.concatMapStringsSep "\n" (r: "  - ${r.name}: ${r.detail}") failed;

  eval-tests =
    if failed != [ ] then
      throw ''
        nixboot eval-tests FAILED (${toString (builtins.length failed)}/${toString (builtins.length results)}):
        ${report}
      ''
    else
      # Depending on `passedCount` forces `results`, so the tests genuinely run under
      # `nix flake check` rather than merely being defined.
      pkgs.runCommand "nixboot-eval-tests" { passedCount = toString (builtins.length results); } ''
        echo "all $passedCount nixboot eval tests passed"
        touch $out
      '';

  inherit (import ./register-entry.nix fixtures) registerBootEntryIdempotencyTest;
  inherit (import ./extra-entry-build.nix fixtures) extraEntryMaintainerBuilds;
  inherit (import ./retention-runtime.nix fixtures) retentionInstallsTest retentionRefusesTest;

in
{
  inherit eval-tests;
  # Unlike the small library fixture in checks/image-artifact.nix, this forces
  # the module output built from an actual evaluated NixOS kernel, initrd and
  # toplevel. A PE check against a stand-in cannot prove those real paths and
  # filenames compose correctly.
  image-artifact-nixos-system = cfg-image-artifact.system.build.nixbootBootArtifact;
  register-boot-entry-idempotency = registerBootEntryIdempotencyTest;
  extra-entry-maintainer-builds = extraEntryMaintainerBuilds;
  ssh-credential-states = import ./ssh-credential-states.nix fixtures;
  lanzaboote-retention-installs = retentionInstallsTest;
  lanzaboote-retention-refuses = retentionRefusesTest;
}
