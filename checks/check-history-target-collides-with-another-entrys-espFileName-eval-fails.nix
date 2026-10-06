# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  fakeToplevel,
  evalFailsBuild,
  check,
  ...
}:
(check "history-target-collides-with-another-entrys-espFileName/eval-fails"
  (evalFailsBuild {
    nixboot.extraEntries.a = {
      toplevel = fakeToplevel;
      espFileName = "x.efi";
      history.keep = 2;
    };
    nixboot.extraEntries.b = {
      toplevel = fakeToplevel;
      espFileName = "x-prev.efi";
    };
  })
  "expected forcing system.build.toplevel to fail (a retained-history target collides with b's own espFileName) but it succeeded"
)
