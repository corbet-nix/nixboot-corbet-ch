# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-image-artifact-write,
  ...
}:
(check "image-artifact/write-self-heal-repairs-nvram" (
  !lib.hasInfix "--no-variables" cfg-image-artifact-write.systemd.services.nixboot-self-heal.serviceConfig.ExecStart
) "write handoff self-heal suppressed firmware-variable repair")
