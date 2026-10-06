# SPDX-License-Identifier: MIT OR Apache-2.0
{
  pkgs,
  lib,
  check,
  cfg-sb-stable,
  ...
}:
(check "efitools-stays-off-on-a-secureBoot-host-that-did-not-ask" (
  !(lib.elem pkgs.efitools cfg-sb-stable.environment.systemPackages)
) "efitools was installed by secureBoot.enable alone -- tools.efitools is its own decision")
