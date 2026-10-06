# SPDX-License-Identifier: MIT OR Apache-2.0
{
  pkgs,
  lib,
  check,
  pathNames,
  cfg-none-unsigned,
  ...
}:
(check "verify-path-excludes-sbctl-and-sbsigntool-when-secureBoot-disabled" (
  !(lib.elem pkgs.sbctl cfg-none-unsigned.systemd.services.nixboot-verify.path)
  && !(lib.elem pkgs.sbsigntool cfg-none-unsigned.systemd.services.nixboot-verify.path)
) "nixboot-verify path: ${builtins.toJSON (pathNames cfg-none-unsigned)}")
