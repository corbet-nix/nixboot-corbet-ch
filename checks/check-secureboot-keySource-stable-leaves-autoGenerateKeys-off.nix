# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-sb-stable, ... }:
(check "secureboot/keySource-stable-leaves-autoGenerateKeys-off" (
  cfg-sb-stable.boot.lanzaboote.autoGenerateKeys.enable == false
) "got: ${builtins.toJSON cfg-sb-stable.boot.lanzaboote.autoGenerateKeys.enable}")
