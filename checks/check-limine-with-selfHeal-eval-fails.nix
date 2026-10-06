# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  evalFailsBuild,
  check,
  ...
}:
(check "limine-with-selfHeal/eval-fails"
  (evalFailsBuild {
    nixboot.loader.program = "limine";
    nixboot.loader.efiVariables = "removable";
    nixboot.loader.selfHeal = true;
  })
  "expected forcing system.build.toplevel to fail (selfHeal hardcodes bootctl, which limine never uses) but it succeeded"
)
