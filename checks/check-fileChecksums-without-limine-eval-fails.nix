# SPDX-License-Identifier: MIT OR Apache-2.0
{
  evalFailsBuild,
  check,
  ...
}:
(check "fileChecksums-without-limine/eval-fails"
  (evalFailsBuild {
    nixboot.loader.program = "systemd-boot";
    nixboot.loader.efiVariables = "removable";
    nixboot.loader.fileChecksums = "enforce";
  })
  "expected forcing system.build.toplevel to fail (only limine has file checksums) but it succeeded"
)
