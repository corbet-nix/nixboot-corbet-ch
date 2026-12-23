# SPDX-License-Identifier: MIT OR Apache-2.0
# modules/restart-deadline.nix -- a restart always ends.
#
# A restart can stand still after "Reached target System Reboot": in a unit that does not stop, in systemd's last
# program, or in a driver on the way down. Then the machine is neither up nor down, and nobody is there. One small
# process starts with the restart, survives systemd's last kill rounds and, if the machine still runs when its time is
# up, resets it through SysRq. It belongs to the system that is LEFT, so it must run here before it is needed.
#
# Out of reach: a kernel that hangs with interrupts off, and a kexec or a firmware that hangs after the restart call.
{ config, lib, pkgs, ... }:
let
  cfg = config.nixboot.restartDeadline;
  # static, so that the waiting process holds nothing on a disk that is about to be unmounted
  busybox = "${pkgs.pkgsStatic.busybox}/bin/busybox";
  dir = "/run/nixboot-restart-deadline";
  # after the units: one sync (30 s at most while it makes no progress) and two kill rounds of 90 s, then unmounting
  lastStage = 30 + 90 + 90 + 60;

  wait = pkgs.writeShellScript "nixboot-restart-deadline" ''
    ${busybox} mkdir -p ${dir}
    ${busybox} cp -f ${busybox} ${dir}/busybox
    # opened now: nothing is looked up by name when the time is up
    # (the kernel log, not /dev/console: that is only the last console= of the command line)
    exec 3> /proc/sysrq-trigger 4> /dev/kmsg
    # root and working directory move to /run too, or the root file system could not be unmounted
    exec ${dir}/busybox chroot ${dir} /busybox sh -c '
      /busybox sleep ${toString cfg.resetSeconds}
      echo "<2>nixboot: the restart did not finish within ${toString cfg.resetSeconds} s, forcing the reset" >&4
      echo b >&3
    '
  '';
in
{
  options.nixboot.restartDeadline = {
    enable = lib.mkEnableOption "a forced reset for a restart that does not finish";

    stopSeconds = lib.mkOption {
      type = lib.types.ints.positive;
      default = 300;
      description = "How long units may take to stop before systemd restarts without them (the job timeout of reboot.target, 30 minutes upstream).";
    };

    resetSeconds = lib.mkOption {
      type = lib.types.ints.positive;
      default = 600;
      description = "A machine that still runs this long after the restart began is reset at once, without sync or unmounting. At least stopSeconds plus 270: systemd's last program needs that long for its sync, its two kill rounds and unmounting.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [{
      assertion = cfg.resetSeconds >= cfg.stopSeconds + lastStage;
      message = "nixboot.restartDeadline.resetSeconds must be at least stopSeconds + ${toString lastStage}: units get their time to stop, then systemd's last program its sync, kill rounds and unmounting.";
    }];

    systemd.targets.reboot.unitConfig.JobTimeoutSec = lib.mkForce "${toString cfg.stopSeconds}s";
    # the process starts with a kexec restart too, which has a limit of its own
    systemd.targets.kexec.unitConfig.JobTimeoutSec = lib.mkForce "${toString cfg.stopSeconds}s";

    systemd.services.nixboot-restart-deadline = {
      description = "Reset the machine if this restart does not finish";
      # restarts only: a power-off that hangs must not come back up
      wantedBy = [ "reboot.target" "kexec.target" ];
      restartIfChanged = false;
      unitConfig = {
        # no Conflicts=shutdown.target: the ordinary stop of units must not reach it
        DefaultDependencies = false;
        SurviveFinalKillSignal = true;
      };
      serviceConfig = {
        Type = "exec";
        ExecStart = wait;
        StandardOutput = "null";
        StandardError = "null";
      };
    };
  };
}
