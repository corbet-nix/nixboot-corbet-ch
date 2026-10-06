# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  assertionFails,
  base,
  check,
  ...
}:
(check "duplicate-uki-id-asserts-even-before-stage" (assertionFails (
  lib.recursiveUpdate base {
    nixboot.systemdBoot = {
      kernels = [
        {
          package = "linux";
          packageBase = "linux";
          id = "same";
        }
        {
          package = "linux-lts";
          packageBase = "linux-lts";
          id = "same";
        }
      ];
    };
  }
)) "expected duplicate UKI ids to fail an assertion")
