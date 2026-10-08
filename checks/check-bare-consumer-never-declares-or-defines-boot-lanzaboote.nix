# SPDX-License-Identifier: MIT OR Apache-2.0
# Guards the two checks above against passing vacuously: in the bare evaluation the
# `boot.lanzaboote` option tree really is absent, and nixboot did not smuggle a value for it
# into the merged config either (a defined-but-undeclared option would have thrown, so this is
# also the "nixboot does not import the lanzaboote module itself" proof).
{
  evalForBare,
  check,
  ...
}:
let
  ev = evalForBare {
    nixboot.loader.program = "limine";
    nixboot.loader.efiVariables = "removable";
  };
in
(check "bare-consumer/never-declares-or-defines-boot-lanzaboote"
  (!(ev.options.boot ? lanzaboote) && !(ev.config.boot ? lanzaboote))
  "expected the bare evaluation to carry neither options.boot.lanzaboote nor config.boot.lanzaboote; options: ${builtins.toJSON (ev.options.boot ? lanzaboote)}, config: ${builtins.toJSON (ev.config.boot ? lanzaboote)}"
)
