# SPDX-License-Identifier: MIT OR Apache-2.0
{
  evalFailsBuild,
  check,
  ...
}:
(check "bios-device-without-limine/eval-fails"
  (evalFailsBuild {
    nixboot.loader.program = "systemd-boot";
    nixboot.loader.efiVariables = "removable";
    nixboot.loader.biosDevice = "/dev/sda";
  })
  "expected forcing system.build.toplevel to fail (only limine has a BIOS stage) but it succeeded"
)
