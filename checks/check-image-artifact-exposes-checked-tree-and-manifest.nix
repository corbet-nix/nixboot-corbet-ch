# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  check,
  cfg-image-artifact,
  ...
}:
(check "image-artifact/exposes-checked-tree-and-manifest" (
  cfg-image-artifact.system.build ? "nixbootBootArtifact"
  && cfg-image-artifact.system.build ? "nixbootBootArtifactManifest"
) "system.build keys: ${builtins.toJSON (builtins.attrNames cfg-image-artifact.system.build)}")
