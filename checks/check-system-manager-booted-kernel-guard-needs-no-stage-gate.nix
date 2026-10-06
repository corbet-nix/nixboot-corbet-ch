# SPDX-License-Identifier: MIT OR Apache-2.0
{
  declared,
  cutover,
  check,
  stage,
  bootedKernelUnit,
  bootedKernelHook,
  ...
}:
(check "booted-kernel/guard-needs-no-stage-gate"
  (
    declared.systemd.services ? "${bootedKernelUnit}"
    && declared.environment.etc ? "${bootedKernelHook}"
    && declared.environment.etc.${bootedKernelHook}.replaceExisting
  )
  "the booted-kernel guard must exist as soon as the backend is enabled: it only reads, so unlike stage/cutover/retireLimine it has no reason to wait for a manual gate"
)
