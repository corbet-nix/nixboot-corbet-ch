# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  fakeToplevel,
  evalFailsBuild,
  check,
  ...
}:
(check "duplicate-espFileName-across-entries/eval-fails"
  (evalFailsBuild {
    nixboot.extraEntries.a = {
      toplevel = fakeToplevel;
      espFileName = "shared.efi";
    };
    nixboot.extraEntries.b = {
      toplevel = fakeToplevel;
      espFileName = "shared.efi";
    };
  })
  "expected forcing system.build.toplevel to fail (two entries resolve to the same ESP path) but it succeeded"
)
