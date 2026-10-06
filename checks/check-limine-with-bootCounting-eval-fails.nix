# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  evalFailsBuild,
  check,
  ...
}:
(check "limine-with-bootCounting/eval-fails"
  (evalFailsBuild {
    nixboot.loader.program = "limine";
    nixboot.loader.efiVariables = "removable";
    nixboot.bootCounting.tries = 3;
  })
  "expected forcing system.build.toplevel to fail (bootCounting.tries is lanzaboote-stub-only) but it succeeded"
)
