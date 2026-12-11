# SPDX-License-Identifier: MIT OR Apache-2.0
{ pkgs }:
let
  fixtures = import ./system-manager-fixtures.nix { inherit pkgs; };
  inherit (fixtures) lib;
  results = map (file: import file fixtures) [
    ./check-system-manager-disabled-no-units-or-native-package-selection.nix
    ./check-system-manager-declared-native-package-selection-is-complete.nix
    ./check-system-manager-secure-boot-selects-sbctl-only-when-enabled.nix
    ./check-system-manager-declared-nixboot-does-not-re-declare-nixcpus-microcode-package.nix
    ./check-system-manager-firmware-tools-selects-fwupd-and-dmidecode.nix
    ./check-system-manager-tools-efitools-selects-efitools-for-system-manager.nix
    ./check-system-manager-tools-hwdetect-selects-hwdetect-for-system-manager.nix
    ./check-system-manager-tools-hwdetect-is-not-installed-by-the-backend-alone.nix
    ./check-system-manager-plymouth-selects-plymouth-for-system-manager.nix
    ./check-system-manager-plymouth-is-not-installed-by-the-backend-alone.nix
    ./check-system-manager-plymouth-never-composes-the-kernel-command-line.nix
    ./check-system-manager-declared-microcode-must-come-from-nixcpu.nix
    ./check-system-manager-declared-no-stage-units-before-explicit-gate.nix
    ./check-system-manager-booted-kernel-guard-needs-no-stage-gate.nix
    ./check-system-manager-booted-kernel-runs-at-boot-and-after-every-kernel-transaction.nix
    ./check-system-manager-booted-kernel-detects-tree-absence-and-release-drift.nix
    ./check-system-manager-booted-kernel-reports-and-never-remediates.nix
    ./check-system-manager-booted-kernel-opt-out-removes-both-unit-and-hook.nix
    ./check-system-manager-stage-manual-stage-and-verify-units-exist.nix
    ./check-system-manager-manual-units-do-not-run-during-system-manager-switch.nix
    ./check-system-manager-cutover-manual-unit-verifies-stage-and-replaces-fallback.nix
    ./check-system-manager-retire-limine-manual-unit-runs-only-after-proven-systemd-boot.nix
    ./check-system-manager-stage-does-not-auto-start-or-overwrite-fallback.nix
    ./check-system-manager-stage-builds-uki-from-native-kernel-pkgbase.nix
    ./check-system-manager-stage-collects-before-the-capacity-gate-not-after-the-install.nix
    ./check-system-manager-collect-runs-independently-of-staging.nix
    ./check-system-manager-collect-never-reclaims-the-booted-entry.nix
    ./check-system-manager-collect-refuses-entirely-when-the-booted-entry-cannot-be-named.nix
    ./check-system-manager-collect-refusal-is-a-failed-unit-not-a-quiet-success.nix
    ./check-system-manager-stage-capacity-failure-names-the-shortfall-in-declared-units.nix
    ./check-system-manager-scripts-no-bare-native-command-invocations.nix
    ./check-system-manager-stage-pacman-hook-rebuilds-ukis-after-native-boot-updates.nix
    ./check-system-manager-secure-stage-signs-the-staged-loader-and-ukis.nix
    ./check-system-manager-secure-stage-without-runtime-sbctl-config-asserts.nix
    ./check-system-manager-secure-cutover-signs-the-final-fallback-loader.nix
    ./check-system-manager-cutover-without-stage-asserts.nix
    ./check-system-manager-retire-limine-without-cutover-or-artifact-guards-asserts.nix
    ./check-system-manager-stage-without-explicit-kernel-cmdline-asserts.nix
    ./check-system-manager-stage-without-kernels-asserts.nix
    ./check-system-manager-duplicate-uki-id-asserts-even-before-stage.nix
  ];

  failed = builtins.filter (result: !result.ok) results;
  report = lib.concatMapStringsSep "\n" (result: "  - ${result.name}: ${result.detail}") failed;
in
(import ./stage-native-tree-runtime.nix { inherit pkgs; })
// {
  system-manager-eval-tests =
    if failed != [ ] then
      throw "nixboot system-manager eval-tests failed:\n${report}"
    else
      pkgs.runCommand "nixboot-system-manager-eval-tests" { } ''
        echo "all ${toString (builtins.length results)} system-manager eval tests passed" > $out
      '';
}
