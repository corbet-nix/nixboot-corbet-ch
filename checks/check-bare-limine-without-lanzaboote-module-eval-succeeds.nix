# SPDX-License-Identifier: MIT OR Apache-2.0
# lanzaboote is an OPTIONAL backend: a host that never composed its module and uses limine must
# evaluate to a full toplevel. This is the exact shape of a consumer such as nixvps on limine.
{
  evalBareFailsBuild,
  check,
  ...
}:
(check "bare-limine-without-lanzaboote-module/eval-succeeds"
  (
    !(evalBareFailsBuild {
      nixboot.loader.program = "limine";
      nixboot.loader.efiVariables = "removable";
      nixboot.loader.editor = true;
      nixboot.generations.keep = 10;
    })
  )
  "expected forcing system.build.toplevel to succeed with limine and NO lanzaboote module composed, but it failed (nixboot defined boot.lanzaboote.* on a host that never declared it?)"
)
