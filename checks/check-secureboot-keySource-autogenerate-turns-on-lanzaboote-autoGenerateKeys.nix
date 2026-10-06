# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-sb-autogenerate, ... }:
(check "secureboot/keySource-autogenerate-turns-on-lanzaboote-autoGenerateKeys" (
  cfg-sb-autogenerate.boot.lanzaboote.autoGenerateKeys.enable == true
) "got: ${builtins.toJSON cfg-sb-autogenerate.boot.lanzaboote.autoGenerateKeys.enable}")
