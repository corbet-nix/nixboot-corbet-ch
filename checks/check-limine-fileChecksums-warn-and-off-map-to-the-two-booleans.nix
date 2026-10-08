# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, evalFor, ... }:
let
  limineFor =
    mode:
    (evalFor {
      nixboot.loader.program = "limine";
      nixboot.loader.efiVariables = "removable";
      nixboot.loader.fileChecksums = mode;
    }).boot.loader.limine;
  warn = limineFor "warn";
  off = limineFor "off";
in
(check "limine/fileChecksums-warn-and-off-map-to-the-two-booleans"
  (
    warn.validateChecksums == true
    && warn.panicOnChecksumMismatch == false
    && off.validateChecksums == false
    && off.panicOnChecksumMismatch == false
    # Only "enforce" enrolls the config (nixpkgs ties enrollConfig to the panic flag).
    && warn.enrollConfig == false
    && off.enrollConfig == false
  )
  "warn: validate=${builtins.toJSON warn.validateChecksums} panic=${builtins.toJSON warn.panicOnChecksumMismatch}; off: validate=${builtins.toJSON off.validateChecksums} panic=${builtins.toJSON off.panicOnChecksumMismatch}"
)
