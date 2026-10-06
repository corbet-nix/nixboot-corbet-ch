# SPDX-License-Identifier: MIT OR Apache-2.0
{
  declared,
  missingMicrocode,
  check,
  ...
}:
(check "declared/microcode-must-come-from-nixcpu" missingMicrocode
  "an enabled NixBoot backend without nixcpu.packages.bootMicrocode.archPackage must fail"
)
