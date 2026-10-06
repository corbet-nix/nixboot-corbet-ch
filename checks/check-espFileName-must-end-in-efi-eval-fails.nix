# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  fakeToplevel,
  evalFailsBuild,
  check,
  ...
}:
(check "espFileName-must-end-in-efi/eval-fails"
  (evalFailsBuild {
    nixboot.extraEntries.x = {
      toplevel = fakeToplevel;
      espFileName = "myhost-rescue";
    };
  })
  "expected forcing system.build.toplevel to fail (espFileName has no .efi suffix) but it succeeded"
)
