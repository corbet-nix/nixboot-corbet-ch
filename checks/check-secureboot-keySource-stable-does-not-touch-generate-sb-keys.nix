# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-sb-stable, ... }:
(check "secureboot/keySource-stable-does-not-touch-generate-sb-keys"
  (!(cfg-sb-stable.systemd.services ? "generate-sb-keys"))
  "systemd.services keys: ${builtins.toJSON (builtins.attrNames cfg-sb-stable.systemd.services)} -- the landlock workaround must be inert on a stable-keyed host, since lanzaboote itself never creates this unit there"
)
