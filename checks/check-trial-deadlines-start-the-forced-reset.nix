# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  evalFor,
  systemdInitrdOn,
  check,
  ...
}:
let
  units = reset: rec {
    config = evalFor {
      imports = [ systemdInitrdOn ];
      nixboot.loader.program = "systemd-boot";
      nixboot.loader.efiVariables = "removable";
      nixboot.trial.enable = true;
      nixboot.trial.healthCheck = [ "/bin/health" ];
      nixboot.restartDeadline.enable = reset;
    };
    system = config.systemd.services.nixboot-trial-deadline.script;
    initrd = config.boot.initrd.systemd.services.nixboot-trial-deadline;
  };
  on = units true;
  off = units false;
in
(check "trial/deadlines-start-the-forced-reset"
  (
    # started before the restart that goes past reboot.target
    lib.hasInfix "start nixboot-restart-deadline.service" (lib.head (lib.splitString "--force reboot" on.system))
    && lib.hasInfix "sysrq-trigger" (lib.last (lib.splitString "--force reboot" on.initrd.script))
    && on.initrd.unitConfig.SurviveFinalKillSignal or false
    && !(lib.hasInfix "nixboot-restart-deadline" off.system)
    && !(lib.hasInfix "sysrq-trigger" off.initrd.script)
  )
  "with nixboot.restartDeadline both deadlines of nixboot.trial must end in the forced reset; system: ${on.system} initrd: ${on.initrd.script}"
)
