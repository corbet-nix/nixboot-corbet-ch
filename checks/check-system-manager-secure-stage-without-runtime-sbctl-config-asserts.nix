# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  assertionFails,
  base,
  check,
  ...
}:
(check "secure-stage-without-runtime-sbctl-config-asserts" (assertionFails (
  lib.recursiveUpdate base {
    nixboot.systemdBoot = {
      secureBoot.enable = true;
    };
  }
)) "expected secureBoot.enable without secureBoot.sbctlConfig to fail an assertion")
