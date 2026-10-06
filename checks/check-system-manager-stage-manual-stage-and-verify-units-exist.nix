# SPDX-License-Identifier: MIT OR Apache-2.0
{
  staged,
  cutover,
  check,
  stage,
  verify,
  ...
}:
(check "stage/manual-stage-and-verify-units-exist" (
  staged.systemd.services ? "${stage}" && staged.systemd.services ? "${verify}"
) "units: ${builtins.toJSON (builtins.attrNames staged.systemd.services)}")

# Absence of WantedBy= is not enough with system-manager: its switch script starts any changed
# service unless X-RestartIfChanged=false is rendered. Every manual unit must opt out explicitly,
# especially cutover, which writes the fallback loader and firmware variables.
