# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  evalFor,
  check,
  ...
}:
(check "secureboot/nixbootEnrollSb-exposed-unconditionally" (
  let
    cfg = evalFor { }; # nixboot.enable = true (fixture default), secureBoot untouched
  in
  cfg.system.build ? "nixbootEnrollSb"
) "system.build keys did not include nixbootEnrollSb")

# An autogenerate-key host's first ESP installation is unsigned by design. The enrollment
# tool must run the evaluated boot-loader installer before sbctl changes firmware policy,
# otherwise the first enforced boot rejects the entire existing chain. Pin both the action
# and its source order; swapping these two lines is a real unbootable-machine regression.
