# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-limine, ... }:
# `cfg-limine` never sets fileChecksums, so nixboot must not write either boolean: whatever
# nixpkgs' own limine module defaults to (currently validate on, panic off) has to come through.
(check "limine/fileChecksums-unset-leaves-nixpkgs-defaults"
  (
    cfg-limine.boot.loader.limine.validateChecksums == true
    && cfg-limine.boot.loader.limine.panicOnChecksumMismatch == false
  )
  "validateChecksums: ${builtins.toJSON cfg-limine.boot.loader.limine.validateChecksums}, panicOnChecksumMismatch: ${builtins.toJSON cfg-limine.boot.loader.limine.panicOnChecksumMismatch}"
)
