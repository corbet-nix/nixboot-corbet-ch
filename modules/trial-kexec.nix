# SPDX-License-Identifier: MIT OR Apache-2.0
# modules/trial-kexec.nix -- nixboot.trial with Limine, which counts no boots.
#
# The boot partition itself is the way back: it goes on naming the old system while `nixboot-kexec` starts the new one
# past the firmware and the loader. One word on that kernel command line arms the health check and the deadlines of
# trial.nix. Only a system whose health check has passed is written to the boot partition, and read back there. Until
# then a restart or a power cycle gives the old one, and that one notes why.
#
# Out of reach: a start that hangs before its initrd without a kernel panic. No timer runs there, only a power cycle helps.
{ config, lib, pkgs, ... }:
let
  limine = config.boot.loader.limine;
  systemd = "${config.systemd.package}/bin";
  profile = "/nix/var/nix/profiles/system";
  record = "/var/lib/nixboot/trial.json";
  # where nixpkgs' installer puts it
  esp = if limine.efiSupport then config.boot.loader.efi.efiSysMountPoint else "/boot";
  # the system on trial and the one to go back to, kept from the garbage collection
  roots = "/nix/var/nix/gcroots/nixboot-trial";
  # NixOS holds this lock from before its checks until the loader is written
  switchLock = "/run/nixos/switch-to-configuration.lock";
  # tells the check below that it is the verdict that installs
  verdictWord = "NIXBOOT_TRIAL_VERDICT";
  readBack = lib.getExe (import ../lib/mk-limine-read-back.nix { inherit pkgs esp; });

  # Adds `--arg NAME VALUE` pairs to the record (`-n`: begins a new one). It is replaced as a whole, and on the disk
  # before anything goes on: the power may go at any moment.
  writeRecord = ''
    write_record() {
      mkdir -p ${dirOf record} \
        && jq "$@" '. + $ARGS.named + {at: (now | todate)}' ${record} > ${record}.new \
        && sync ${record}.new && mv ${record}.new ${record} && sync ${dirOf record}
    }
  '';

  start = pkgs.writeShellApplication {
    name = "nixboot-kexec";
    runtimeInputs = [ pkgs.coreutils pkgs.jq pkgs.kexec-tools pkgs.util-linux ];
    text = ''
      # nixboot-kexec [--check] [SYSTEM]: restarts into SYSTEM (without a name: what the system profile names), on trial.
      # Status 3: refused, and the machine goes on as before. --check asks everything a start asks and starts nothing.
      ${writeRecord}
      refuse() { echo "nixboot-kexec: refused, $1" >&2 || true; exit 3; }

      check=
      if [ "''${1-}" = --check ]; then check=1; shift; fi
      new=$(readlink -f "''${1:-${profile}}")
      [ -e "$new/etc/systemd/system/nixboot-trial-verdict.service" ] || refuse "$new has no nixboot.trial that would confirm it"

      # neither a switch nor a second start meanwhile
      mkdir -p ${dirOf switchLock}
      exec 9>> ${switchLock}
      flock -n 9 || refuse "a switch or another start is running"
      if [ -e ${record} ] && [ "$(jq -r .result ${record})" = running ]; then
        refuse "a trial is running, nixboot-trial-verdict.service ends it"
      fi
      old=$(${readBack}) || refuse "the way back is not whole"
      [ "$old" != "$new" ] || refuse "the boot partition already names $new, that is no way back"
      [ -e "$old/etc/systemd/system/nixboot-trial-verdict.service" ] || refuse "$old, on the boot partition, has no nixboot.trial that would note the fall back"

      # What is loaded and not started has to go again, whatever ends this: the next ordinary restart would start it.
      work=$(mktemp -d /run/nixboot-kexec.XXXXXX) loaded=
      leave() {
        trap "" HUP INT TERM PIPE
        rm -rf "$work"
        [ -z "$loaded" ] || kexec --unload || { echo "nixboot-kexec: $new is still loaded, the next restart would start it" >&2; exit 3; }
      }
      trap leave EXIT
      # taken when the program that runs just now has ended, so never in the middle of a load
      trap 'refuse "stopped by a signal"' HUP INT TERM PIPE

      # in memory and for root only: this initrd holds the machine's keys
      cat "$new/initrd" > "$work/initrd"
      TMPDIR=$work "$new/append-initrd-secrets" "$work/initrd" || refuse "the initrd secrets of $new cannot be read here"
      loaded=1
      kexec --load "$new/kernel" --initrd="$work/initrd" \
        --command-line="$(cat "$new/kernel-params") init=$new/init nixboot.trial" || refuse "the kernel of $new cannot be loaded"
      [ -z "$check" ] || exit 0

      # Both systems stay in the store whatever is collected meanwhile. From here on it is all or nothing.
      trap "" HUP INT TERM PIPE
      if ln -sfn "$old" ${roots}-previous && ln -sfn "$new" ${roots}-system \
        && write_record -n --arg system "$new" --arg previous "$old" --arg result running --arg why "" \
        && ${systemd}/systemctl kexec
      then
        loaded=
      else
        rm -f ${record} ${roots}-system
        refuse "the restart could not be started"
      fi
    '';
  };
in
{
  config = lib.mkIf (config.nixboot.trial.enable && limine.enable) {
    assertions = [{
      assertion = toString (config.boot.kernel.sysctl."kernel.kexec_load_disabled" or "") != "1";
      message = "nixboot.trial starts a new system by kexec when the loader is Limine, and kernel.kexec_load_disabled forbids that (security.protectKernelImage sets it).";
    }];

    environment.systemPackages = [ start ];

    # Until the verdict the boot partition is the way back: no switch may write it.
    system.preSwitchChecks.nixbootTrialRuns = ''
      case "$2" in switch | boot) ;; *) exit 0 ;; esac
      if [ -z "''${${verdictWord}-}" ] && [ -e ${record} ] && [ "$(${lib.getExe pkgs.jq} -r .result ${record})" = running ]; then
        echo "nixboot-trial: a system is on trial, the boot partition stays as it is until nixboot-trial-verdict.service has ended that" >&2
        exit 1
      fi
    '';

    # On the disk before the check is asked: if the power goes now, this is what tells the old system how far it came.
    systemd.services.nixboot-trial-health.preStart = ''
      echo "nixboot-trial: this start is on trial, asking the health check"
      ${systemd}/journalctl --sync || true
    '';

    systemd.services.nixboot-trial-verdict = {
      description = "Write the system that passed its trial to the boot partition, or note why it did not";
      wantedBy = [ "multi-user.target" ];
      requires = [ "nixboot-trial-health.service" ];
      after = [ "multi-user.target" "nixboot-trial-health.service" ];
      unitConfig.ConditionPathExists = record;
      restartIfChanged = false;
      path = [ pkgs.coreutils pkgs.jq pkgs.util-linux config.nix.package ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        ${writeRecord}
        verdict() {
          echo "nixboot-trial: $1''${2:+, $2}"
          write_record --arg result "$1" --arg why "$2"
          rm -f ${roots}-system
        }
        field() { jq -r ".$1" ${record}; }

        [ "$(field result)" = running ] || exit 0
        new=$(readlink -f /run/booted-system)
        previous=$(field previous)

        if [ "$new" != "$(field system)" ]; then
          said=$(${systemd}/journalctl -o cat -n 5 --since "@$(jq '.at | fromdate' ${record})" \
            _SYSTEMD_UNIT=nixboot-trial-health.service + _SYSTEMD_UNIT=nixboot-trial-deadline.service) || true
          case $said in
            "") why="it never got to its health check: a hang, a kernel panic, no disk key, or the power went" ;;
            *"not confirmed in time"*) why="not healthy in time: $said" ;;
            *) why="cut off before it was confirmed (power, kernel panic, or a restart by hand): $said" ;;
          esac
          # or the next loader installation could bring the failed one back; before the record, which ends the trial
          nix-env -p ${profile} --set "$previous"
          verdict "fell back" "$why"
          exit 0
        fi

        # Healthy. Or the loader started it, without the word: then the power went while it was being written, after it had
        # passed.
        TMPDIR=$(mktemp -d /run/nixboot-trial.XXXXXX)
        trap 'rm -rf "$TMPDIR"' EXIT
        export TMPDIR ${verdictWord}=1

        ready() {
          mountpoint -q ${esp} || { echo "${esp} is not mounted"; return 1; }
          # The installer does not sync the files before the menu that names them. This way each step is on the disk before
          # the next one, and a power cut finds the old menu or a whole new system. Stays so until the next start.
          mount -o remount,sync ${esp} || return 1
          # The installer only warns when it cannot make the initrd secrets, and goes on to a menu without the key. So they
          # are tried first, in the place it uses ($TMPDIR), those of the way back too.
          for system in "$new" "$previous"; do
            "$system/append-initrd-secrets" "$TMPDIR/tried" || { echo "the initrd secrets of $system cannot be made"; return 1; }
            rm -f "$TMPDIR/tried"
          done
          # A switch that is refused just now still holds this lock, and the installation does not wait for it. After a
          # start nothing has made its directory yet.
          mkdir -p ${dirOf switchLock} && flock ${switchLock} true
        }
        install() {
          nix-env -p ${profile} --set "$1" && "$1/bin/switch-to-configuration" boot && ${readBack} "$1"
        }

        if ! ready > "$TMPDIR/said" 2>&1; then
          nix-env -p ${profile} --set "$previous"
          why=$(tail -n 5 "$TMPDIR/said")
        elif install "$new" > "$TMPDIR/said" 2>&1; then
          cat "$TMPDIR/said"
          verdict good ""
          exit 0
        else
          why=$(tail -n 5 "$TMPDIR/said")
          # the menu may name the new system already, and not be whole
          if install "$previous" > "$TMPDIR/back" 2>&1; then
            why="the old system was written again: $why"
          else
            why="AND THE OLD ONE COULD NOT BE WRITTEN AGAIN ($(tail -n 2 "$TMPDIR/back")): $why"
          fi
        fi
        verdict "not installed" "$why"
        exit 1
      '';
    };
  };
}
