# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  declared,
  plymouth,
  staged,
  check,
  ...
}:
(check "plymouth/is-not-installed-by-the-backend-alone" (
  !(lib.elem "plymouth" declared.nixboot.systemdBoot.archPackages)
) "packages: ${builtins.toJSON declared.nixboot.systemdBoot.archPackages}")

# The option's doc promises it never touches the command line, and the promise is load-bearing:
# a later revision that "helpfully" appended `splash` would silently change what every staged
# UKI boots with, on a surface whose whole contract is that it is rendered verbatim.
