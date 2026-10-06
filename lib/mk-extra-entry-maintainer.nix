# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  pkgs,
  cfg,
  registerBootEntry,
  historyFileNameFor,
  historyFileNamesFor,
}:
name: entry:
let
  espDir = "${cfg.esp.mountPoint}/EFI/Linux";
  historyFileNames = historyFileNamesFor entry.espFileName entry.history.keep;
  espFile = "${espDir}/${builtins.head historyFileNames}";
  relPath = "/EFI/Linux/${entry.espFileName}";

  # EVAL SAFETY, same technique as nixram's own documented convention
  # (modules/default.nix's "EVAL SAFETY" header): never index or
  # interpolate a possibly-null value directly. `entry.sign.pkiBundle`
  # can legitimately be null while `entry.sign.enable = true` is an
  # INVALID configuration this module rejects via the assertion below
  # -- but assertions only fire when something forces
  # `system.build.toplevel` (or another assertion-guarded path), and
  # this derivation is exposed UNCONDITIONALLY (see the bottom of this
  # file) so CI can build and shellcheck every maintainer even on a
  # host, or a check fixture, that never reaches that gate. A poison
  # placeholder keeps construction eval-safe either way; the real
  # enforcement is the assertion, not this fallback.
  dbKeyDir =
    if entry.sign.pkiBundle != null then
      "${entry.sign.pkiBundle}/keys/db"
    else
      "/nixboot-extra-entries-MISSING-sign.pkiBundle-see-assertions";
in
pkgs.writeShellApplication {
  name = "nixboot-extra-entry-${name}";
  runtimeInputs = [
    pkgs.systemdUkify
    pkgs.coreutils
    pkgs.diffutils
  ]
  ++ lib.optional entry.sign.enable pkgs.sbsigntool
  ++ lib.optional entry.bootEntry.enable registerBootEntry;
  text = ''
    set -euo pipefail
    work="$(mktemp -d)"
    trap 'rm -rf "$work"' EXIT

    # ── 1. build a SELF-CONTAINED UKI ──────────────────────────────────
    # init= pins the toplevel directly, exactly as the source pipeline's
    # own comment states it: "so no stick-side Nix profile bookkeeping is
    # needed". Whether ${entry.toplevel}'s own closure is actually present
    # in whatever /nix/store this host's boot mounts at switch-root is
    # the CONSUMER's responsibility -- nixboot only builds and places the
    # boot artifact, the same boundary it already draws for the ESP
    # itself (declared, never created).
    cmdline="init=${entry.toplevel}/init $(cat ${entry.toplevel}/kernel-params)"
    uki="$work/${entry.espFileName}"
    osrel=()
    [ -e "${entry.toplevel}/etc/os-release" ] && osrel=(--os-release="@${entry.toplevel}/etc/os-release")
    ukify build \
      --linux="${entry.toplevel}/kernel" \
      --initrd="${entry.toplevel}/initrd" \
      --cmdline="$cmdline" \
      "''${osrel[@]}" \
      --output="$uki"

    ${lib.optionalString entry.sign.enable ''
      # ── 2. sign with the declared PKI's db key ───────────────────────
      signed="$work/${entry.espFileName}.signed"
      if [ ! -r "${dbKeyDir}/db.key" ] || [ ! -r "${dbKeyDir}/db.pem" ]; then
        echo "nixboot-extra-entry-${name}: signing key not readable at ${dbKeyDir} -- refusing to place an entry that was declared signed but cannot actually be signed" >&2
        exit 1
      fi
      sbsign --key "${dbKeyDir}/db.key" --cert "${dbKeyDir}/db.pem" --output "$signed" "$uki"
      placed="$signed"
    ''}
    ${lib.optionalString (!entry.sign.enable) ''
      placed="$uki"
    ''}

    # ── 3. retain history + place atomically ──────────────────────────
    mkdir -p "${espDir}"
    ${lib.optionalString (entry.history.keep > 1) ''
      if [ -f "${espFile}" ] && ! cmp -s "$placed" "${espFile}"; then
        ${lib.concatMapStringsSep "\n" (index: ''
          if [ -f "${espDir}/${historyFileNameFor entry.espFileName (index - 1)}" ]; then
            cp -f "${espDir}/${
              historyFileNameFor entry.espFileName (index - 1)
            }" "${espDir}/${historyFileNameFor entry.espFileName index}"
          fi
        '') (lib.reverseList (lib.range 1 (entry.history.keep - 1)))}
      fi
    ''}
    install -m0644 "$placed" "${espFile}.new"
    mv -f "${espFile}.new" "${espFile}"   # rename = atomic on the same fs
    ${lib.optionalString (entry.history.keep > 1) ''
      # A newly-adopted history depth can start with only the current UKI
      # on disk. Backfill missing slots from the nearest known-good image;
      # this never replaces an existing older slot.
      ${lib.concatMapStringsSep "\n" (index: ''
        if [ ! -f "${espDir}/${historyFileNameFor entry.espFileName index}" ]; then
          cp -f "${espDir}/${
            historyFileNameFor entry.espFileName (index - 1)
          }" "${espDir}/${historyFileNameFor entry.espFileName index}"
        fi
      '') (lib.range 1 (entry.history.keep - 1))}
    ''}
    sync

    ${lib.optionalString entry.bootEntry.enable ''
      # ── 4. register a firmware boot entry (idempotent, self-healing) ──
      nixboot-register-boot-entry --esp ${lib.escapeShellArg cfg.esp.mountPoint} --label ${lib.escapeShellArg entry.bootEntry.label} --relpath ${lib.escapeShellArg relPath}
    ''}

    echo "nixboot-extra-entry-${name}: placed ${espFile}"
  '';
}
