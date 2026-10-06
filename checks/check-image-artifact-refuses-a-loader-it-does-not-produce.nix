# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  evalFailsBuild,
  check,
  ...
}:
(check "image-artifact/refuses-a-loader-it-does-not-produce" (evalFailsBuild {
  nixboot.loader.program = "none";
  nixboot.loader.efiVariables = "removable";
  nixboot.imageArtifact = {
    enable = true;
    deviceClass = "nixvps";
  };
}) "an imageArtifact using loader.program = none reached system.build.toplevel")
