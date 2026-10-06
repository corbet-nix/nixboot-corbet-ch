# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  fakeToplevel,
  evalFailsBuild,
  check,
  ...
}:
(check "invalid-attribute-name/eval-fails"
  (evalFailsBuild {
    nixboot.extraEntries."has a space" = {
      toplevel = fakeToplevel;
      espFileName = "x.efi";
    };
  })
  "expected forcing system.build.toplevel to fail (attribute name is not a valid systemd unit name component) but it succeeded"
)
