# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  fakeToplevel,
  evalFailsBuild,
  check,
  ...
}:
(check "sign-enable-without-any-pkiBundle/eval-fails"
  (evalFailsBuild {
    nixboot.extraEntries.x = {
      toplevel = fakeToplevel;
      espFileName = "x.efi";
      sign.enable = true;
    };
  })
  "expected forcing system.build.toplevel to fail (sign.enable = true with no pkiBundle anywhere) but it succeeded"
)
