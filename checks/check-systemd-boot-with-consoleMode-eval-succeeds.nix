# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  evalFailsBuild,
  check,
  ...
}:
(check "systemd-boot-with-consoleMode/eval-succeeds"
  (
    !(evalFailsBuild {
      nixboot.loader.program = "systemd-boot";
      nixboot.loader.efiVariables = "removable";
      nixboot.loader.consoleMode = "auto";
    })
  )
  "expected forcing system.build.toplevel to succeed (consoleMode is valid on the systemd-boot family) but it failed"
)

# --- the flip side of every limine-with-X/eval-fails check above: a clean limine host with
# NONE of the systemd-boot/lanzaboote-only knobs touched builds fine -- proving the new
# combined assertion is silent when satisfied, not merely that it fires when violated ---
