# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  assertionFails,
  base,
  check,
  stage,
  ...
}:
(check "stage-without-explicit-kernel-cmdline-asserts" (assertionFails (
  lib.recursiveUpdate base {
    nixboot.systemdBoot = {
      stage.enable = true;
      kernelCmdline = null;
    };
  }
)) "expected a stage configuration without kernelCmdline to fail an assertion")
