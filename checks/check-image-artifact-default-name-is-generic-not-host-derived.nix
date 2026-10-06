# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-image-artifact, ... }:
(check "image-artifact/default-name-is-generic-not-host-derived" (
  cfg-image-artifact.nixboot.imageArtifact.name == "nixvps-primary"
) "imageArtifact.name: ${cfg-image-artifact.nixboot.imageArtifact.name}")
