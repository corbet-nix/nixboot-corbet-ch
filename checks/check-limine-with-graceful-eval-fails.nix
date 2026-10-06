# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  evalFailsBuild,
  check,
  ...
}:
(check "limine-with-graceful/eval-fails"
  (evalFailsBuild {
    nixboot.loader.program = "limine";
    nixboot.loader.efiVariables = "removable";
    nixboot.loader.graceful = true;
  })
  "expected forcing system.build.toplevel to fail (graceful has no limine equivalent) but it succeeded"
)
