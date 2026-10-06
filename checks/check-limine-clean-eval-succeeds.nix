# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  evalFailsBuild,
  check,
  ...
}:
(check "limine-clean/eval-succeeds"
  (
    !(evalFailsBuild {
      nixboot.loader.program = "limine";
      nixboot.loader.efiVariables = "removable";
      nixboot.loader.editor = true;
      nixboot.generations.keep = 10;
    })
  )
  "expected forcing system.build.toplevel to succeed (a clean limine config touches none of the refused knobs) but it failed"
)

# --- secureBoot.pkiBundle / keySource actually reach boot.lanzaboote.* -----------------
