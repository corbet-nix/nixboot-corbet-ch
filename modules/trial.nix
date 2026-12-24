# SPDX-License-Identifier: MIT OR Apache-2.0
# modules/trial.nix -- a way back from a new system that does not come up, on NixOS.
#
# With systemd-boot every new system gets ONE boot (boot counting). It is confirmed only when the machine's own health
# check passes (boot-complete.target, then systemd-bless-boot). Unconfirmed, a timer in the initrd or in the system
# restarts the machine, and the loader takes the system that last booted successfully. Only that system and the newest
# one stay bootable. Stands alone: it does not need `nixboot.enable`.
#
# Limine counts nothing: trial-kexec.nix has the way back there. The health check and the deadlines here serve both.
#
# Out of reach: a frozen kernel (no timer runs), and a failure of the loader itself.
{ config, options, lib, pkgs, ... }:
let
  cfg = config.nixboot.trial;

  guid = "4a67b082-0a4c-41cf-b6c7-440b29bb8c4f";
  efivar = name: "/sys/firmware/efi/efivars/${name}-${guid}";
  # Set by systemd-boot only when the entry it started carries a boot counter.
  countVar = efivar "LoaderBootCountPath";

  profile = "/nix/var/nix/profiles/system";
  roots = "/nix/var/nix/gcroots/nixboot-trial";
  coreutils = "${pkgs.coreutils}/bin";
  loader = config.boot.loader.systemd-boot;
  esp = if (loader.xbootldrMountPoint or null) != null then loader.xbootldrMountPoint else config.boot.loader.efi.efiSysMountPoint;
  systemctl = "${config.systemd.package}/bin/systemctl";

  # What puts a start on trial, and what says that the trial is over.
  byKexec = config.boot.loader.limine.enable;
  onTrial = if byKexec then { ConditionKernelCommandLine = "nixboot.trial"; } else { ConditionPathExists = countVar; };
  healthy = "/run/nixboot-trial-healthy";
  confirmed = if byKexec then "[ -e ${healthy} ]" else "${systemctl} is-active --quiet systemd-bless-boot.service";

  # `systemctl --force reboot` goes past reboot.target, which is what starts the forced reset of restart-deadline.nix.
  # Without it a restart that hangs would keep a machine down that nobody can reset. In the system the deadline starts
  # that reset itself; the initrd has no such unit, there the deadline waits on and does it.
  forced = config.nixboot.restartDeadline;
  startReset = lib.optionalString forced.enable "${coreutils}/timeout 10 ${systemctl} start nixboot-restart-deadline.service || true\n";
  resetAfterwards = lib.optionalString forced.enable (" || true\n" + ''
    sleep ${toString forced.resetSeconds}
    echo "<2>nixboot: the restart did not finish within ${toString forced.resetSeconds} s, forcing the reset" > /dev/kmsg
    echo b > /proc/sysrq-trigger'');

  # A default or preferred entry stored in the firmware outranks what loader.conf says once the newest system is
  # marked bad (LoaderEntryPreferred even before), and is followed without looking at the boot counter. Both stay empty.
  clearFirmwareDefault = ''
    if [ -e ${efivar "LoaderEntryDefault"} ]; then
      ${config.systemd.package}/bin/bootctl set-default "" || echo "nixboot-trial: the firmware's default entry could not be cleared" >&2
    fi
    if [ -e ${efivar "LoaderEntryPreferred"} ]; then
      ${config.systemd.package}/bin/bootctl set-preferred "" || echo "nixboot-trial: the firmware's preferred entry could not be cleared" >&2
    fi
  '';

  # The writer of the loader entries deletes what it no longer wants BEFORE it writes the new entries, and the proven
  # system's entry is among them whenever its text changes. For that window it gets a copy under a name the writer
  # does not touch (it removes nixos-*.conf only). With no nixos-* entry left the loader starts the first one there is.
  spareOfProven = "${esp}/loader/entries/proven.conf";
  entryOfProven = ''
    for entry in ${esp}/loader/entries/nixos-*.conf; do
      [ -e "$entry" ] || continue
      if ${pkgs.gnugrep}/bin/grep -qE "init=$proven/init( |\$)" "$entry"; then
        present=$entry
        break
      fi
    done
  '';

  # Runs before the loader is written, so the loader only ever sees the generations kept here.
  keepTwo = ''
    case "$2" in switch | boot) ;; *) exit 0 ;; esac
    # an installation or an image build: there is no running system to keep
    [ -e /run/booted-system ] || exit 0

    ${clearFirmwareDefault}

    booted=$(${coreutils}/readlink -f /run/booted-system)
    ${coreutils}/mkdir -p ${roots}
    # the receiver's way back after a failed health check: the system running now must survive a garbage collection
    ${coreutils}/ln -sfnT "$(${coreutils}/readlink -f /run/current-system)" ${roots}/previous
    # "proven" is the system this machine booted, unless that boot is still on trial
    if [ ! -e ${countVar} ] || ${systemctl} is-active --quiet systemd-bless-boot.service; then
      ${coreutils}/ln -sfnT "$booted" ${roots}/proven
    fi
    if [ ! -e ${roots}/proven ]; then
      echo "nixboot-trial: no boot confirmed yet, every generation is kept"
      exit 0
    fi
    proven=$(${coreutils}/readlink -f ${roots}/proven)
    incoming=$(${coreutils}/readlink -f "$1")
    current=$(${coreutils}/readlink -f ${profile})

    # the lowest generation number of a system: its loader entry is the oldest one, and keeps its boot counter state
    generation_of() {
      for link in ${profile}-*-link; do
        if [ "$(${coreutils}/readlink -f "$link")" = "$1" ]; then
          number=''${link#${profile}-}
          echo "''${number%-link}"
        fi
      done | ${coreutils}/sort -n | ${coreutils}/head -n 1
    }

    nix_env() { ${config.nix.package}/bin/nix-env -p ${profile} "$@"; }

    for system in "$proven" "$booted" "$incoming" "$current"; do
      [ -n "$(generation_of "$system")" ] || nix_env --set "$system"
    done
    nix_env --switch-generation "$(generation_of "$current")"

    present=
    ${entryOfProven}
    if [ -n "$present" ]; then
      ${coreutils}/cp -f "$present" ${spareOfProven}
      ${coreutils}/sync -f ${esp}/loader/entries
    else
      # nothing to hold on to: whatever the loader can start now stays until the writer has given the proven one an entry
      echo "nixboot-trial: the proven system has no loader entry yet, every generation is kept"
      exit 0
    fi

    keep=" "
    for system in "$proven" "$booted" "$incoming" "$current"; do
      keep="$keep$(generation_of "$system") "
    done
    drop=()
    for link in ${profile}-*-link; do
      number=''${link#${profile}-}
      number=''${number%-link}
      case "$keep" in *" $number "*) ;; *) drop+=("$number") ;; esac
    done
    if [ "''${#drop[@]}" -gt 0 ]; then
      nix_env --delete-generations "''${drop[@]}"
    fi
  '';

  # Runs after the loader is written. The loader's entry file is named after its text, so a system gets a new,
  # counted entry whenever that text changes (a generation number, an nixpkgs that words entries differently). The
  # proven system has had its try: its entry is never counted again, or a single bad start could lose the way back.
  uncountProven = ''
    if [ -e ${roots}/proven ]; then
      proven=$(${coreutils}/readlink -f ${roots}/proven)
      for entry in ${esp}/loader/entries/nixos-*+*.conf; do
        [ -e "$entry" ] || continue
        if ${pkgs.gnugrep}/bin/grep -qE "init=$proven/init( |\$)" "$entry"; then
          ${coreutils}/mv -f "$entry" "''${entry%+*}.conf"
        fi
      done
      ${coreutils}/sync -f ${esp}/loader/entries
      # the copy goes only once the proven system has an entry of its own again
      present=
      ${entryOfProven}
      if [ -n "$present" ]; then
        ${coreutils}/rm -f ${spareOfProven}
        ${coreutils}/sync -f ${esp}/loader/entries
      fi
    fi
  '';

  # tries = 1: "+0-1" in the started file's name is the first and only try. A later start of the same entry (nothing
  # else left to start) has another count and is not restarted again, so there is no restart loop.
  firstTry = lib.optionalString (!byKexec) ''
    case "$(${coreutils}/tr -d '\0' < ${countVar})" in
      *+0-1.conf) ;;
      *) exit 0 ;;
    esac
  '';

  deadlineTimer = after: {
    description = "Deadline for the confirmation of a system on trial";
    unitConfig = {
      DefaultDependencies = false;
      # survive emergency mode: that is one of the states to leave
      IgnoreOnIsolate = true;
    } // onTrial;
    timerConfig = {
      OnBootSec = after;
      AccuracySec = "1s";
    };
  };
in
{
  imports = [ ./trial-kexec.nix ./restart-deadline.nix ];

  options.nixboot.trial = {
    enable = lib.mkEnableOption "one boot for every new system (with Limine: for one started by `nixboot-kexec`), a confirmation by health check and the way back to the last proven one";

    healthCheck = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = lib.literalExpression ''[ "''${healthGate}/bin/health-gate" ]'';
      description = ''
        Command (absolute path first) that decides whether a freshly booted system is kept. After multi-user.target on
        a boot on trial it is run, again and again (healthRetrySeconds apart), until it exits with status 0, which
        confirms. A system that never passes is restarted by the deadline.
      '';
    };

    healthRetrySeconds = lib.mkOption {
      type = lib.types.ints.positive;
      default = 30;
      description = "Pause before the health check is asked again.";
    };

    initrdDeadline = lib.mkOption {
      type = lib.types.str;
      default = "10min";
      description = "A system on trial that is still in the initrd this long after the kernel started (hung, or waiting for its disk key) is restarted.";
    };

    systemDeadline = lib.mkOption {
      type = lib.types.str;
      default = "20min";
      description = "A system on trial that is not confirmed this long after the kernel started is restarted. Longer than initrdDeadline plus the health check.";
    };

    watchdogSeconds = lib.mkOption {
      type = lib.types.nullOr lib.types.ints.positive;
      default = 60;
      description = ''
        RuntimeWatchdogSec of the service manager, in the initrd too: it arms the hardware watchdog where the machine
        has one, so a hard lockup ends in a reset. A value the machine sets itself wins. The watchdog of the restart
        stays as it is. null leaves both alone.
      '';
    };

    panicSeconds = lib.mkOption {
      type = lib.types.ints.positive;
      default = 30;
      description = "Seconds after a kernel panic until the machine restarts itself (the kernel's panic= parameter).";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        # boot.initrd.systemd.enable is gone on newer nixpkgs (every initrd is systemd's): read it only while it is live
        assertion = (config.boot.loader.systemd-boot.enable || byKexec)
          && (!(options.boot.initrd.systemd.enable.visible or true) || config.boot.initrd.systemd.enable);
        message = "nixboot.trial needs boot.loader.systemd-boot or boot.loader.limine, and the systemd initrd (boot.initrd.systemd.enable).";
      }
      {
        assertion = cfg.healthCheck != [ ];
        message = "nixboot.trial.healthCheck is empty: without a check of its own every system that starts would be kept.";
      }
    ];

    boot.loader.systemd-boot.bootCounting = {
      enable = true;
      tries = 1;
    };
    boot.loader.systemd-boot.extraInstallCommands = uncountProven;
    # A specialisation is a spare entry of the SAME system. Sorted with the others it would be started right after its
    # failed system, before the proven one; a later sort key puts every spare behind every main entry.
    boot.loader.systemd-boot.sortKey = lib.mkIf config.isSpecialisation (lib.mkDefault "nixos-spare");
    boot.kernelParams = [ "panic=${toString cfg.panicSeconds}" ];
    # not systemd.watchdog_sec= on the command line: it would set the restart and kexec watchdogs to the same value,
    # and systemd-shutdown pings only while it unmounts. Weaker than a module's own default, stronger than none.
    systemd.settings.Manager.RuntimeWatchdogSec = lib.mkIf (cfg.watchdogSeconds != null) (lib.mkOverride 1100 "${toString cfg.watchdogSeconds}s");
    boot.initrd.systemd.settings.Manager.RuntimeWatchdogSec = lib.mkIf (cfg.watchdogSeconds != null) (lib.mkOverride 1100 "${toString cfg.watchdogSeconds}s");

    system.preSwitchChecks = lib.mkIf (!byKexec) { nixbootTrialKeep = keepTwo; };

    systemd.services.nixboot-trial-firmware = lib.mkIf (!byKexec) {
      description = "Keep the firmware free of a stored default boot entry";
      wantedBy = [ "multi-user.target" ];
      serviceConfig.Type = "oneshot";
      script = clearFirmwareDefault;
    };

    systemd.services.nixboot-trial-health = {
      description = "Health check of a system on trial";
      requiredBy = [ "boot-complete.target" ];
      before = [ "boot-complete.target" ];
      after = [ "multi-user.target" ];
      unitConfig = onTrial;
      restartIfChanged = false;
      stopIfChanged = false;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        TimeoutStartSec = "infinity";
      };
      # a late network or a slow service is no reason to give a good system up: only the deadline ends this
      script = ''
        until ${lib.escapeShellArgs cfg.healthCheck}; do
          echo "nixboot-trial: not healthy yet, asking again"
          ${coreutils}/sleep ${toString cfg.healthRetrySeconds}
        done
      '';
      postStart = lib.mkIf byKexec "${coreutils}/touch ${healthy}";
    };

    systemd.timers.nixboot-trial-deadline = deadlineTimer cfg.systemDeadline // {
      wantedBy = [ "timers.target" ];
    };
    systemd.services.nixboot-trial-deadline = {
      description = "Restart a system on trial that was not confirmed in time";
      unitConfig = {
        DefaultDependencies = false;
        IgnoreOnIsolate = true;
      };
      restartIfChanged = false;
      serviceConfig = {
        Type = "oneshot";
        StandardOutput = "journal+console";
      };
      script = ''
        ${firstTry}
        if ${confirmed}; then
          exit 0
        fi
        echo "nixboot-trial: not confirmed in time, restarting"
        ${startReset}${systemctl} --force reboot
      '';
    };

    boot.initrd.systemd.storePaths = lib.optional (!byKexec) "${coreutils}/tr";
    boot.initrd.systemd.timers.nixboot-trial-deadline = lib.recursiveUpdate (deadlineTimer cfg.initrdDeadline) {
      wantedBy = [ "initrd.target" "sysinit.target" ];
      # gone before the switch to the real root; the system has its own deadline
      unitConfig.Conflicts = "initrd-switch-root.target";
      unitConfig.Before = "initrd-switch-root.target";
    };
    boot.initrd.systemd.services.nixboot-trial-deadline = {
      description = "Restart a system on trial that did not leave the initrd in time";
      unitConfig = {
        DefaultDependencies = false;
        IgnoreOnIsolate = true;
      } // lib.optionalAttrs forced.enable { SurviveFinalKillSignal = true; };
      serviceConfig = {
        Type = "oneshot";
        StandardOutput = "journal+console";
      };
      script = ''
        ${firstTry}
        echo "nixboot-trial: still in the initrd at the deadline, restarting"
        systemctl --force reboot${resetAfterwards}
      '';
    };
  };
}
