# SPDX-License-Identifier: MIT OR Apache-2.0
{
  evalFailsBuild,
  check,
  ...
}:
(check "bios-partition-index-without-bios-device/eval-fails"
  (evalFailsBuild {
    nixboot.loader.program = "limine";
    nixboot.loader.efiVariables = "removable";
    nixboot.loader.biosPartitionIndex = 1;
  })
  "expected forcing system.build.toplevel to fail (an index without a device is never applied) but it succeeded"
)
