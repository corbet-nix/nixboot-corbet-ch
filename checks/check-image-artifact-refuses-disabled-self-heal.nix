# SPDX-License-Identifier: MIT OR Apache-2.0
{ evalFailsBuild, check, ... }:
(check "image-artifact/refuses-disabled-self-heal" (evalFailsBuild {
  nixboot.loader.program = "systemd-boot";
  nixboot.loader.efiVariables = "removable";
  nixboot.loader.selfHeal = false;
  nixboot.imageArtifact = {
    enable = true;
    deviceClass = "nixvps";
  };
}) "an offline-baked imageArtifact was allowed to disable bootctl self-heal")

# --- decoupling from loader.program / secureBoot.enable (requirement 3) -------------
