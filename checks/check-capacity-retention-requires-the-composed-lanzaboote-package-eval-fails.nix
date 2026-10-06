# SPDX-License-Identifier: MIT OR Apache-2.0
{ evalFailsBuild, check, ... }:
(check "capacity-retention/requires-the-composed-lanzaboote-package/eval-fails" (evalFailsBuild {
  nixboot.loader.program = "lanzaboote";
  nixboot.esp.capacityMiB = 512;
  nixboot.generations.capacity.enable = true;
}) "expected capacity retention without its composed lzbt package to fail but it succeeded")
