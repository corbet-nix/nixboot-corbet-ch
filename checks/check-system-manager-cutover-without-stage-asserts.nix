# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  assertionFails,
  base,
  cutover,
  check,
  stage,
  ...
}:
(check "cutover-without-stage-asserts" (assertionFails (
  lib.recursiveUpdate base {
    nixboot.systemdBoot = {
      cutover.enable = true;
    };
  }
)) "expected cutover.enable without stage.enable to fail an assertion")
