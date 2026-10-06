# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  fakeToplevel,
  evalFailsBuild,
  check,
  ...
}:
(check "espFileName-nixos-prefix-collision/eval-fails"
  (evalFailsBuild {
    nixboot.extraEntries.x = {
      toplevel = fakeToplevel;
      espFileName = "nixos-extra.efi";
    };
  })
  "expected forcing system.build.toplevel to fail (espFileName starts with the reserved 'nixos-' GC prefix) but it succeeded"
)
