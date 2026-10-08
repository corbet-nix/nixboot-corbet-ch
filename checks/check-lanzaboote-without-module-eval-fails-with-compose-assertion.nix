# SPDX-License-Identifier: MIT OR Apache-2.0
# loader.program = "lanzaboote" on a host that did not compose the lanzaboote module must fail
# with nixboot's own instruction -- not with a bare "option boot.lanzaboote does not exist" eval
# error. Reading the failed assertions at all proves the evaluation reached the assertion list.
{
  evalBareFailsBuild,
  bareFailedAssertionMessages,
  lib,
  check,
  ...
}:
let
  host = {
    nixboot.loader.program = "lanzaboote";
    nixboot.loader.efiVariables = "removable";
  };
  messages = bareFailedAssertionMessages host;
in
(check "lanzaboote-without-module/eval-fails-with-compose-assertion"
  (
    evalBareFailsBuild host
    && lib.any (m: lib.hasInfix "nixosModules.lanzaboote" m && lib.hasInfix "boot.lanzaboote" m) messages
  )
  "expected the toplevel to fail through nixboot's compose-lanzaboote assertion, got failed assertions: ${builtins.toJSON messages}"
)
