# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  evalFailsBuild,
  check,
  ...
}:
(check "limine-with-consoleMode/eval-fails"
  (evalFailsBuild {
    nixboot.loader.program = "limine";
    nixboot.loader.efiVariables = "removable";
    nixboot.loader.consoleMode = "auto";
  })
  "expected forcing system.build.toplevel to fail (consoleMode has no limine equivalent) but it succeeded"
)
