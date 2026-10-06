# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  assertionFails,
  base,
  check,
  stage,
  ...
}:
(check "stage-without-kernels-asserts" (assertionFails (
  lib.recursiveUpdate base {
    nixboot.systemdBoot = {
      stage.enable = true;
      kernels = [ ];
    };
  }
)) "expected a stage configuration without kernels to fail an assertion")
