# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  assertionFails,
  base,
  cutover,
  retirement,
  check,
  stage,
  ...
}:
(check "retire-limine-without-cutover-or-artifact-guards-asserts" (assertionFails (
  lib.recursiveUpdate base {
    nixboot.systemdBoot = {
      stage.enable = true;
      retireLimine.enable = true;
    };
  }
)) "expected Limine retirement without cutover and explicit artifact protection to fail assertions")
