# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  lib,
  evalFailsBuild,
  check,
  ...
}:
(check "limine-with-secureBoot/eval-fails"
  (evalFailsBuild {
    nixboot.loader.program = "limine";
    nixboot.loader.efiVariables = "removable";
    nixboot.secureBoot.enable = true;
    nixboot.secureBoot.pkiBundle = "/var/lib/some-pki";
  })
  "expected forcing system.build.toplevel to fail (secureBoot.enable requires loader.program == \"lanzaboote\") but it succeeded"
)
