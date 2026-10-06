# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-image-artifact, ... }:
(check "image-artifact/derives-required-self-heal" cfg-image-artifact.nixboot.loader.selfHeal
  "nixboot.loader.selfHeal remained false on an offline-baked artifact"
)
