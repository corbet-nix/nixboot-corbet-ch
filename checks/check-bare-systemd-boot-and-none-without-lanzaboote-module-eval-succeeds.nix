# SPDX-License-Identifier: MIT OR Apache-2.0
# The other two non-lanzaboote loader programs must also evaluate without the lanzaboote module.
{
  evalBareFailsBuild,
  check,
  ...
}:
(check "bare-systemd-boot-and-none-without-lanzaboote-module/eval-succeeds"
  (
    !(evalBareFailsBuild {
      nixboot.loader.program = "systemd-boot";
      nixboot.loader.efiVariables = "removable";
    })
    && !(evalBareFailsBuild {
      nixboot.loader.program = "none";
    })
  )
  "expected forcing system.build.toplevel to succeed with systemd-boot and with none and NO lanzaboote module composed, but one of them failed"
)
