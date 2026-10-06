# SPDX-License-Identifier: MIT OR Apache-2.0
{
  pkgs,
  system,
  lib,
  evalFor,
  check,
  cfg-none-unsigned,
  cfg-signed-decoupled,
  ...
}:
let
  extraEntryMaintainerBuilds =
    let
      unsigned = cfg-none-unsigned.system.build.extraEntryMaintainers.rescue;
      signedWithBootEntry = cfg-signed-decoupled.system.build.extraEntryMaintainers.bmc;
      # Same "reference it to force the build, not just prove the attribute exists"
      # technique, now covering nixboot-enroll-sb too (added alongside the
      # boot.initrd.systemd.enable assertion above) -- forces its own
      # writeShellApplication shellcheck pass under `nix flake check`.
      enrollSbTool = (evalFor { }).system.build.nixbootEnrollSb;
    in
    pkgs.runCommand "nixboot-extra-entry-maintainers-build-check" { } ''
      echo "unsigned maintainer built: ${unsigned}"
      echo "signed + bootEntry maintainer built: ${signedWithBootEntry}"
      echo "nixboot-enroll-sb built: ${enrollSbTool}"
      touch $out
    '';

  # ── BUILD-level proof of the Lanzaboote retention wrapper's firmware guards ─────────
  #
  # These two derivations RUN modules/lanzaboote-retention.nix's own script, unmodified,
  # against stand-in `bootctl`/`findmnt`/`lsblk` binaries, a scratch ESP, scratch profile
  # links, and a `lzbt` that records its arguments instead of writing firmware. Nothing
  # here is simulated except the three answers the guards ask the live system for, which
  # is the point: the wrapper decides deletions on those answers.
  #
  # A source-text `hasInfix` cannot tell "refuses when it must" from "refuses always",
  # and the difference between those two was a storage host that could not complete a
  # single `nixos-rebuild switch` for as long as the state lasted. So both directions are
  # executed, and the ESP is inspected afterwards.
  #
  # The seam is `passthru.mkTestVariant` (see that module's own note, and the identical
  # mechanism in lib/register-boot-entry.nix): the script invokes every tool by absolute
  # store path on purpose, so PATH order cannot reach them.
  #
  # The three scratch paths are RELATIVE, so everything these tests create lives inside
  # the build directory: the wrapper only ever uses `esp.mountPoint` as a path prefix, and
  # the alternative -- a fixed absolute path such as /tmp/nixboot-retention-esp -- is a
  # name two of these builds would fight over on any builder running without a sandbox.

in
{
  inherit extraEntryMaintainerBuilds;
}
