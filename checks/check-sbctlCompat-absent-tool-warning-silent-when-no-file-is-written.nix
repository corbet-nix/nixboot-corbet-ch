# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-none-unsigned,
  ...
}:
(check "sbctlCompat-absent-tool-warning-silent-when-no-file-is-written" (
  !(lib.any (w: lib.hasInfix "tools.sbctl.enable is false" w) cfg-none-unsigned.warnings)
) "warned about an /etc/sbctl/sbctl.conf that a host with no pkiBundle never receives")
