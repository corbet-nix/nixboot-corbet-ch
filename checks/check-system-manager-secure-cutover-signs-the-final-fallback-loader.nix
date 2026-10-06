# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  cutover,
  check,
  cutoverUnit,
  ...
}:
(check "secure-cutover-signs-the-final-fallback-loader" (lib.hasInfix "sign -s \"$fallback_output\""
  cutover.systemd.services.${cutoverUnit}.script
) "secure final cutover does not sign the active fallback loader")
