# SPDX-License-Identifier: MIT OR Apache-2.0
{
  bootedKernelOff,
  check,
  bootedKernelUnit,
  bootedKernelHook,
  ...
}:
(check "booted-kernel/opt-out-removes-both-unit-and-hook" (
  !(bootedKernelOff.systemd.services ? "${bootedKernelUnit}")
  && !(bootedKernelOff.environment.etc ? "${bootedKernelHook}")
) "units: ${builtins.toJSON (builtins.attrNames bootedKernelOff.systemd.services)}")
