# SPDX-License-Identifier: MIT OR Apache-2.0
# lib/sysmgr-verify.nix -- stage and booted-kernel verification scripts.
#
# Plain builders over explicitly passed inputs (never `_module.args`).
{
  pkgs,
  lib,
  cfg,
  bootedKernelStatusFile,
  stageScript,
}:
let
  verifyScript = ''
    set -euo pipefail

    # Native PATH -- see the note on `stageScript` below for why an absolutely-invoked
    # /usr/bin/* script still needs it.
    export PATH=/usr/bin:/usr/local/bin:''${PATH:-}

    esp=${lib.escapeShellArg cfg.esp.mountPoint}
    prefix=${lib.escapeShellArg cfg.uki.prefix}
    fail=0

    for command in /usr/bin/head; do
      [ -x "$command" ] || {
        echo "nixboot: required native command is absent: $command" >&2
        exit 1
      }
    done

    check_efi() {
      local file="$1"
      if [ -s "$file" ] && [ "$(/usr/bin/head -c2 "$file")" = "MZ" ]; then
        echo "PASS  nixboot: $file is a non-empty EFI image"
      else
        echo "FAIL  nixboot: $file is missing or not an EFI image" >&2
        fail=1
      fi
    }

    check_efi "$esp/EFI/systemd/systemd-bootx64.efi"
    [ -s "$esp/loader/loader.conf" ] || { echo "FAIL  nixboot: loader.conf is missing" >&2; fail=1; }
    ${lib.concatMapStrings (kernel: ''
      check_efi "$esp/EFI/Linux/$prefix-${kernel.id}.efi"
      ${lib.optionalString kernel.fallback ''check_efi "$esp/EFI/Linux/$prefix-${kernel.id}-fallback.efi"''}
    '') cfg.kernels}

    if [ "$fail" -ne 0 ]; then
      echo "nixboot: staged systemd-boot verification failed; retain the current boot path." >&2
      exit 1
    fi
    echo "nixboot: staged loader and UKIs verified. Select EFI/systemd/systemd-bootx64.efi once from firmware before any cutover."
  '';

  # Staleness of the BOOTED kernel, which is a different question from every other check in this
  # backend: those ask whether the artifacts on the ESP are the ones NixBoot declared, this asks
  # whether the kernel this host is actually executing still exists on disk. A native kernel
  # upgrade replaces /usr/lib/modules/<release> wholesale. Modules already resident keep working,
  # so nothing looks wrong; the next on-demand modprobe is what fails, in whichever subsystem
  # happens to ask first, with an error that describes that subsystem and not the kernel. This
  # unit exists so the condition is stated where it is true rather than rediscovered from a
  # downstream symptom.
  #
  # It reports and stops there. No reboot, no install, no restore — the same ownership line
  # nixnet draws in its own BEHAVIORS.md (OWN-2): a layer that acts on its own judgement destroys
  # the evidence of the fault underneath it and makes its own action the story. Rebooting is a
  # deploy concern with a different blast radius and a different owner. What this unit owes the
  # operator is an unambiguous statement, not a decision.
  bootedKernelVerifyScript = ''
    set -euo pipefail

    # Native PATH -- see the note on `stageScript` below for why an absolutely-invoked
    # /usr/bin/* script still needs it.
    export PATH=/usr/bin:/usr/local/bin:''${PATH:-}

    for command in /usr/bin/basename /usr/bin/install /usr/bin/mv /usr/bin/uname; do
      [ -x "$command" ] || {
        echo "nixboot: required native command is absent: $command" >&2
        exit 1
      }
    done

    status_file=${lib.escapeShellArg bootedKernelStatusFile}
    running="$(/usr/bin/uname -r)"
    modules_dir="/usr/lib/modules/$running"
    fail=0
    lines=()
    shopt -s nullglob

    # Every verdict goes to both the log and the status file, so the two can never disagree about
    # what this run found. FAIL additionally goes to stderr, where systemd marks it.
    record() {
      lines+=("$1")
      if [ "''${2:-pass}" = fail ]; then
        fail=1
        echo "$1" >&2
      else
        echo "$1"
      fi
    }

    # Same discovery the stage script uses: pkgbase, not a filename convention, is what ties an
    # installed module tree back to the native package that owns it.
    installed_releases() {
      local base="$1" candidate
      for candidate in /usr/lib/modules/*; do
        [ -f "$candidate/pkgbase" ] || continue
        [ "$(<"$candidate/pkgbase")" = "$base" ] || continue
        /usr/bin/basename "$candidate"
      done
    }

    # Check 1 — does the running kernel still have a module tree at all?
    if [ -d "$modules_dir" ]; then
      record "PASS  nixboot: booted kernel $running still owns its module tree at $modules_dir"
    else
      record "FAIL  nixboot: booted kernel $running has no module tree at $modules_dir. A native kernel transaction removed it. Modules already loaded keep working, so this host looks healthy while every on-demand module load from now on fails — the symptom will appear in whichever subsystem asks for a module first and will describe that subsystem, not this. Reboot into the installed kernel to resolve it. NixBoot will not reboot, install, or restore anything on its own." fail
    fi

    # Check 2 — is the running release still the installed release of its own native package?
    # This is the half that stays true when a module-preserving hook keeps Check 1 green: the tree
    # is there, but the package has moved on and this host is executing yesterday's kernel.
    booted_base=""
    [ ! -f "$modules_dir/pkgbase" ] || booted_base="$(<"$modules_dir/pkgbase")"

    if [ -n "$booted_base" ]; then
      releases=()
      while IFS= read -r release; do
        releases+=("$release")
      done < <(installed_releases "$booted_base")

      others=()
      for release in "''${releases[@]}"; do
        [ "$release" = "$running" ] || others+=("$release")
      done

      if [ "''${#others[@]}" -eq 0 ]; then
        record "PASS  nixboot: native package $booted_base is installed at $running, the release this host booted"
      else
        # A second tree for the SAME package is what a module-preserving native hook
        # (kernel-modules-hook, mkmm) deliberately leaves behind, and it is exactly the state those
        # hooks make invisible: Check 1 stays green because the old tree was kept, so nothing else
        # on the host reports that the running kernel is no longer the installed one. Distinguished
        # from plain absence because the two need different words to be actionable.
        record "FAIL  nixboot: this host booted $running from native package $booted_base, but $booted_base also has ''${others[*]} installed. A newer kernel is on disk and this host is still executing the older one; a reboot is what converges them. NixBoot will not reboot anything." fail
      fi
    else
      # Check 1 has already failed here — the tree that would name the owning package is the tree
      # that is gone. Report the declared kernels' installed releases anyway: that is the operator's
      # answer to "what replaced it", and it costs nothing to state.
      record "SKIP  nixboot: $modules_dir/pkgbase is unreadable, so the booted kernel's native package identity cannot be established; the declared kernels below are what is installed now"
      ${lib.concatMapStrings (kernel: ''
        declared_releases=()
        while IFS= read -r release; do
          declared_releases+=("$release")
        done < <(installed_releases ${lib.escapeShellArg kernel.packageBase})
        record "SKIP  nixboot: declared kernel ${kernel.packageBase} (UKI id ${kernel.id}) is installed at ''${declared_releases[*]:-nothing}"
      '') cfg.kernels}
    fi

    /usr/bin/install -d -m0755 "$(/usr/bin/dirname "$status_file")"
    printf '%s\n' "''${lines[@]}" > "$status_file.new"
    /usr/bin/mv -f "$status_file.new" "$status_file"

    if [ "$fail" -ne 0 ]; then
      echo "nixboot: the booted kernel no longer matches what is installed on this host. Full verdict: $status_file" >&2
      exit 1
    fi
    echo "nixboot: booted kernel and installed kernel agree; module tree intact."
  '';

in
{
  inherit
    verifyScript
    bootedKernelVerifyScript
    ;
}
