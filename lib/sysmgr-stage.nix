# SPDX-License-Identifier: MIT OR Apache-2.0
# lib/sysmgr-stage.nix -- kernel collection and staging scripts.
#
# Plain builders over explicitly passed inputs (never `_module.args`).
{
  pkgs,
  lib,
  cfg,
  cmdlineFile,
  loaderConfFile,
}:
let
  kernelCalls = lib.concatMapStrings (kernel: ''
    build_uki ${lib.escapeShellArg kernel.packageBase} ${lib.escapeShellArg kernel.id} ${
      if kernel.fallback then "yes" else "no"
    }
  '') cfg.kernels;

  # The exact ESP filenames the DECLARATION asks for. Derived from `kernels`, not from what a
  # build produced -- that difference is what lets collection run before staging, which is the
  # whole point of separating them (see collectFunction).
  desiredUkiNames = lib.concatMap (
    kernel:
    [ "${cfg.uki.prefix}-${kernel.id}.efi" ]
    ++ lib.optional kernel.fallback "${cfg.uki.prefix}-${kernel.id}-fallback.efi"
  ) cfg.kernels;

  # Reclamation of NixBoot-owned ESP files that no declared kernel wants.
  #
  # This used to run only AFTER a successful staging, which deadlocks: staging needs ESP space,
  # the space is held by artifacts only collection can free, and collection sat behind the step it
  # was supposed to unblock. On a 512 MiB ESP carrying several UKIs that is not a theoretical
  # ordering nit -- it is the state where the boot subsystem can no longer update itself and says
  # so only as a capacity error. Collection therefore depends on nothing but the declaration: no
  # mkinitcpio run, no staging directory, no free space.
  #
  # Ownership is unchanged: the unique UKI prefix is still the only thing considered. A foreign
  # rescue image, vendor firmware capsule, Limine artifact or the active fallback is never a
  # candidate, before or after this change.
  collectFunction = ''
    collect_stale_ukis() {
      local linux_dir="$esp/EFI/Linux"
      local existing base current_entry size boot_status
      local pruned=0 freed=0

      # Read by the caller. NOT local: the standalone unit turns a refusal into a failed unit,
      # while staging only notes it and lets the capacity gate speak for itself.
      collect_skipped=no

      [ -d "$linux_dir" ] || return 0

      # Never collect the entry this host actually booted, even if the declaration has since moved
      # on and no longer names it. Same invariant the Lanzaboote retention path enforces one layer
      # over: a running kernel's boot entry is not garbage because a config changed, and firmware
      # is the only authority on which entry that is.
      #
      # So this DELETION path runs only when firmware can be asked and answers. "Is it in the
      # declared set?" is a different question and not a fallback for this one -- the booted entry
      # being absent from the declared set is precisely the case this guard exists for (a kernel
      # dropped from `kernels` while the host still runs it), and precisely the case where matching
      # on the declared set alone would delete it. Collection is an optimisation; a running
      # kernel's boot entry is not, so when the authority is unavailable nothing is collected.
      if [ ! -x /usr/bin/bootctl ]; then
        echo "nixboot: /usr/bin/bootctl is absent, so the booted entry cannot be identified; refusing to collect anything." >&2
        collect_skipped=yes
        return 0
      fi

      boot_status="$(LC_ALL=C /usr/bin/bootctl --esp-path="$esp" status 2>&1 || true)"

      # bootctl can report a valid loader while also saying firmware loaded it from a DIFFERENT
      # ESP. `Current Entry` then names a file on that other partition, so matching it by basename
      # against this one could protect the wrong file and delete the right one.
      case "$boot_status" in
        *"reports a different partition UUID"*)
          echo "nixboot: firmware booted a different ESP from $esp; refusing to collect anything." >&2
          collect_skipped=yes
          return 0
          ;;
      esac

      current_entry="$(printf '%s\n' "$boot_status" |
        /usr/bin/sed -n -E 's/^[[:space:]]*Current Entry:[[:space:]]*(.+\.efi).*$/\1/p')"

      if [ -z "$current_entry" ]; then
        echo "nixboot: firmware did not report a Current Entry for $esp, so the booted entry cannot be identified; refusing to collect anything." >&2
        collect_skipped=yes
        return 0
      fi

      for existing in "$linux_dir/$prefix-"*.efi "$linux_dir/$prefix-"*.efi.new "$linux_dir/$prefix-"*.efi.tmp; do
        base="$(/usr/bin/basename "$existing")"

        if [ "$base" = "$current_entry" ]; then
          echo "nixboot: keeping $base -- firmware reports it as the entry this host booted"
          continue
        fi
    ${lib.optionalString (desiredUkiNames != [ ]) ''
      case "$base" in
        ${lib.concatMapStringsSep "|" lib.escapeShellArg desiredUkiNames}) continue ;;
      esac
    ''}
        size="$(/usr/bin/stat --format=%s "$existing" 2>/dev/null || echo 0)"
        /usr/bin/rm -f -- "$existing"
        pruned=$((pruned + 1))
        freed=$((freed + size))
      done

      echo "nixboot: collected $pruned stale NixBoot UKI artifact(s), $((freed / 1024 / 1024)) MiB reclaimed."
    }
  '';

  collectScript = ''
    set -euo pipefail

    # Native PATH -- see the note on `stageScript` below for why an absolutely-invoked
    # /usr/bin/* script still needs it.
    export PATH=/usr/bin:/usr/local/bin:''${PATH:-}

    esp=${lib.escapeShellArg cfg.esp.mountPoint}
    prefix=${lib.escapeShellArg cfg.uki.prefix}

    # bootctl is a hard requirement HERE, unlike in staging: this unit's entire job is a deletion
    # sweep, and it cannot prove which entry booted this host without it.
    for command in /usr/bin/basename /usr/bin/bootctl /usr/bin/findmnt /usr/bin/rm /usr/bin/sed /usr/bin/stat; do
      [ -x "$command" ] || {
        echo "nixboot: required native command is absent: $command" >&2
        exit 1
      }
    done

    [ -d "$esp" ] || { echo "nixboot: ESP mount point does not exist: $esp" >&2; exit 1; }
    [ "$(/usr/bin/findmnt -no FSTYPE --target "$esp")" = "vfat" ] || {
      echo "nixboot: $esp is not the mounted FAT ESP; refusing to collect boot artifacts." >&2
      exit 1
    }
    shopt -s nullglob

    ${collectFunction}

    collect_stale_ukis

    # An operator asked this unit to reclaim space and it declined. That must be visible as a
    # failed unit, not a green one that quietly did nothing.
    [ "$collect_skipped" = no ] || {
      echo "nixboot: no artifacts were collected -- see the refusal above. This unit reclaims space only when firmware can name the entry this host booted." >&2
      exit 1
    }
  '';

  # The module tree the installed native package owns for one pkgbase: prints its path, or says why
  # there is no single answer and returns 1.
  #
  # A module-preserving pacman hook (Arch `kernel-modules-hook`) keeps the RUNNING kernel's tree
  # across an update, so for a short while two trees carry the same pkgbase: the new one the package
  # owns, and the old one a hook restored. Only the first is what a UKI must be built from, and
  # pacman is the one authority on which that is -- the restored tree is in no package's file list.
  # "Exactly one" stays the rule, over the OWNED trees: none or several still refuse, because
  # building a UKI from a guess is worse than building none.
  #
  # `modulesDir` and `pacman` are parameters only so the runtime check can point the very same text
  # at a scratch directory and a stand-in; the units always render the native defaults.
  nativeKernelTreeFunction =
    {
      modulesDir ? "/usr/lib/modules",
      pacman ? "/usr/bin/pacman",
    }:
    ''
      native_kernel_tree() {
        local package_base="$1" module_dir
        local -a matches=()

        for module_dir in ${modulesDir}/*; do
          [ -f "$module_dir/pkgbase" ] || continue
          [ "$(<"$module_dir/pkgbase")" = "$package_base" ] || continue
          ${pacman} -Qqo "$module_dir/pkgbase" > /dev/null 2>&1 || continue
          matches+=("$module_dir")
        done

        if [ "''${#matches[@]}" -ne 1 ]; then
          echo "nixboot: expected exactly one pacman-owned kernel tree for pkgbase $package_base; found ''${#matches[@]}." >&2
          return 1
        fi
        printf '%s\n' "''${matches[0]}"
      }
    '';

  stageScript = ''
    set -euo pipefail

    # THE NATIVE PATH, AND WHY EVERY SCRIPT HERE NEEDS IT DESPITE CALLING BY ABSOLUTE PATH.
    #
    # Every native command below is invoked as `/usr/bin/<name>`, so a unit's own PATH looks
    # irrelevant. It is not. Those absolute paths are SHELL SCRIPTS on Arch --
    # `/usr/bin/mkinitcpio` begins `#!/usr/bin/env bash` -- and `env bash` resolves through the
    # PATH of the process that execs it. A generated unit's PATH is a handful of nix store
    # directories (coreutils, findutils, gnugrep, gnused, systemd-minimal) and contains no bash.
    #
    # MEASURED, not theorised: without this, the UKI build died with `env: 'bash': No such file or
    # directory` and `status=127`, on every kernel update, for five days -- while every preflight
    # check below passed, because the binaries genuinely were present and executable. The result
    # was a machine running a kernel whose package had already been replaced, carrying no UKI for
    # the kernel it actually had installed, and nothing anywhere saying so.
    #
    # `/usr/bin` and not `pkgs.bash`: this module is the native-Arch plane, it installs nothing,
    # and it already hardcodes `/usr/bin/*` throughout. Handing a native script a nix bash would be
    # a different and less honest coupling than letting it find its own interpreter.
    export PATH=/usr/bin:/usr/local/bin:''${PATH:-}

    esp=${lib.escapeShellArg cfg.esp.mountPoint}
    prefix=${lib.escapeShellArg cfg.uki.prefix}
    secure_boot=${if cfg.secureBoot.enable then "yes" else "no"}
    sbctl_config=${
      if cfg.secureBoot.sbctlConfig == null then "''" else lib.escapeShellArg cfg.secureBoot.sbctlConfig
    }

    required_commands=(/usr/bin/basename /usr/bin/df /usr/bin/du /usr/bin/findmnt /usr/bin/install /usr/bin/mkinitcpio /usr/bin/mktemp /usr/bin/pacman /usr/bin/rm /usr/bin/sed /usr/bin/stat)
    [ "$secure_boot" != yes ] || required_commands+=(/usr/bin/sbctl)
    for command in "''${required_commands[@]}"; do
      [ -x "$command" ] || {
        echo "nixboot: required native command is absent: $command" >&2
        echo "nixboot: activate the declared native package set before staging." >&2
        exit 1
      }
    done

    [ -d "$esp" ] || { echo "nixboot: ESP mount point does not exist: $esp" >&2; exit 1; }
    [ "$(/usr/bin/findmnt -no FSTYPE --target "$esp")" = "vfat" ] || {
      echo "nixboot: $esp is not the mounted FAT ESP; refusing to write boot artifacts." >&2
      exit 1
    }
    staging_dir="$(/usr/bin/mktemp -d /var/tmp/nixboot-systemd-boot.XXXXXX)"
    trap '/usr/bin/rm -rf "$staging_dir"' EXIT
    shopt -s nullglob

    ${collectFunction}

    # BEFORE the capacity check, not after the install. Collection needs nothing this staging run
    # produces, so running it first is what keeps a full ESP recoverable: the artifacts that would
    # free the space are exactly the ones no declared kernel wants. Deleting them cannot break a
    # declared boot path, and the booted entry is excluded regardless of what the declaration says.
    #
    # A refusal (no bootctl, a different ESP, no Current Entry) is NOT fatal here: it has already
    # printed why, and staging is not a reclamation request. Either the declared set still fits --
    # in which case nothing was needed -- or the capacity gate below refuses with its own explicit
    # shortfall. Collection is never a precondition for staging, only an aid to it.
    collect_stale_ukis

    ${nativeKernelTreeFunction { }}

    build_uki() {
      local package_base="$1" id="$2" fallback="$3"
      local module_dir release output

      module_dir="$(native_kernel_tree "$package_base")" || exit 1
      release="$(/usr/bin/basename "$module_dir")"
      output="$staging_dir/$prefix-$id.efi"
      /usr/bin/mkinitcpio --kernel "$release" --uki "$output" --cmdline ${cmdlineFile}

      if [ "$fallback" = yes ]; then
        output="$staging_dir/$prefix-$id-fallback.efi"
        /usr/bin/mkinitcpio --kernel "$release" --uki "$output" --cmdline ${cmdlineFile} -S autodetect
      fi
    }

    ${kernelCalls}

    # Build everything off the ESP first. The ESP remains untouched until the exact new UKI
    # sizes fit, so a small ESP fails closed instead of leaving a partial staged boot path.
    loader_source=/usr/lib/systemd/boot/efi/systemd-bootx64.efi
    loader_output="$esp/EFI/systemd/systemd-bootx64.efi"
    mapfile -t df_lines < <(/usr/bin/df -B1 --output=avail "$esp")
    available_bytes="''${df_lines[1]//[[:space:]]/}"
    case "$available_bytes" in
      ""|*[!0-9]*)
        echo "nixboot: could not determine free space on $esp." >&2
        exit 1
        ;;
    esac

    required_bytes=$((1024 * 1024)) # FAT allocation and metadata reserve.
    add_required_bytes() {
      local source="$1" destination="$2" source_bytes destination_bytes
      source_bytes="$(/usr/bin/stat --format=%s "$source")"
      destination_bytes=0
      [ ! -f "$destination" ] || destination_bytes="$(/usr/bin/stat --format=%s "$destination")"
      if [ "$source_bytes" -gt "$destination_bytes" ]; then
        required_bytes=$((required_bytes + source_bytes - destination_bytes))
      fi
    }

    add_required_bytes "$loader_source" "$loader_output"
    for uki in "$staging_dir"/*.efi; do
      add_required_bytes "$uki" "$esp/EFI/Linux/$(/usr/bin/basename "$uki")"
    done
    if [ "$available_bytes" -lt "$required_bytes" ]; then
      # Say the number in the unit the declaration is written in. `esp.capacityMiB`,
      # `generations.capacity.*` and every ESP budget in this family are MiB, so a bare byte count
      # forces an operator to do arithmetic before they can act on it. Bytes stay for precision.
      echo "nixboot: insufficient ESP capacity on $esp -- need $((required_bytes / 1024 / 1024)) MiB, have $((available_bytes / 1024 / 1024)) MiB (need $required_bytes bytes, have $available_bytes)." >&2
      echo "nixboot: stale NixBoot artifacts were already collected above, so this is what the declared UKI set genuinely costs; no ESP files were changed." >&2
      echo "nixboot: reduce the declared set (a kernel's fallback = false is usually the largest single UKI), or grow the ESP. NixBoot will not drop a declared boot artifact on its own." >&2
      exit 1
    fi

    /usr/bin/install -d -m0755 "$esp/EFI/Linux"
    # This intentionally does not write EFI/BOOT/BOOTX64.EFI and does not touch NVRAM. The
    # current loader remains the recovery path until an operator verifies this staged one locally.
    /usr/bin/install -Dm0644 "$loader_source" "$loader_output"
    [ "$secure_boot" != yes ] || /usr/bin/sbctl --config "$sbctl_config" sign -s "$loader_output"
    /usr/bin/install -Dm0644 ${cmdlineFile} /etc/kernel/cmdline
    /usr/bin/install -Dm0644 ${loaderConfFile} "$esp/loader/loader.conf"

    for uki in "$staging_dir"/*.efi; do
      output="$esp/EFI/Linux/$(/usr/bin/basename "$uki")"
      /usr/bin/install -m0644 "$uki" "$output"
      [ "$secure_boot" != yes ] || /usr/bin/sbctl --config "$sbctl_config" sign -s "$output"
    done

    # Second pass, same collector: the pre-staging call cannot see a `.new`/`.tmp` leftover this
    # run's own install may have produced. It is deliberately the SAME function rather than a
    # second prune loop -- two implementations of "what does NixBoot own" is how one of them ends
    # up deleting something the other protects.
    collect_stale_ukis

    echo "nixboot: staged systemd-boot at $esp/EFI/systemd/systemd-bootx64.efi"
    echo "nixboot: current firmware entry and EFI/BOOT fallback were intentionally not changed."
  '';

in
{
  inherit
    kernelCalls
    desiredUkiNames
    collectFunction
    collectScript
    nativeKernelTreeFunction
    stageScript
    ;
}
