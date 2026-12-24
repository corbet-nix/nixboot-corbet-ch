# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  evalFor,
  systemdInitrdOn,
  check,
  ...
}:
let
  trial = extra: evalFor {
    imports = [ systemdInitrdOn extra ];
    nixboot.loader.program = "limine";
    nixboot.loader.efiVariables = "removable";
    nixboot.trial.enable = true;
    nixboot.trial.healthCheck = [ "/bin/health" ];
  };
  on = trial { };
  # what a hardened host sets: kernel.kexec_load_disabled
  noKexec = trial { security.protectKernelImage = true; };
  refusals = c: map (a: a.message) (lib.filter (a: !a.assertion) c.assertions);
in
(check "limine/trial-is-started-by-kexec"
  (
    refusals on == [ ]
    && lib.any (p: lib.getName p == "nixboot-kexec") on.environment.systemPackages
    && on.systemd.services ? nixboot-trial-verdict
    && on.system.preSwitchChecks ? nixbootTrialRuns
    # systemd-boot's half stays out
    && !(on.systemd.services ? nixboot-trial-firmware)
    && lib.any (lib.hasInfix "kexec_load_disabled") (refusals noKexec)
  )
  "with limine nixboot.trial must bring nixboot-kexec and its verdict, and refuse a kernel that may not load another; refusals: ${builtins.toJSON (refusals on)}, without kexec: ${builtins.toJSON (refusals noKexec)}"
)
