# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  evalFailsBuild,
  check,
  ...
}:
(check "toplevel-required/eval-fails"
  (evalFailsBuild {
    nixboot.extraEntries.x = {
      espFileName = "x.efi";
    };
  })
  "expected forcing system.build.toplevel to fail (toplevel has no default and was not set) but it succeeded"
)

# --- no extraEntries declared at all: everything stays a clean no-op ----------------
