# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  declared,
  check,
  bootedKernelUnit,
  ...
}:
(check "booted-kernel/runs-at-boot-and-after-every-kernel-transaction" (
  declared.systemd.services.${bootedKernelUnit}.wantedBy == [ "multi-user.target" ]
  && lib.hasInfix "Target = usr/lib/modules/*/pkgbase" declared.nixboot.systemdBoot.bootedKernel.hookText
  && lib.hasInfix "Operation = Remove" declared.nixboot.systemdBoot.bootedKernel.hookText
  && lib.hasInfix "When = PostTransaction" declared.nixboot.systemdBoot.bootedKernel.hookText
  # `restart`, never `start`: this is a RemainAfterExit oneshot, and `start` on one that has
  # already succeeded is a no-op -- it would leave the previous verdict standing after the
  # exact transaction that invalidated it, which is the whole failure this guard exists for.
  && lib.hasInfix "systemctl restart nixboot-booted-kernel-verify.service" declared.nixboot.systemdBoot.bootedKernel.hookText
  && !(lib.hasInfix "systemctl start nixboot-booted-kernel-verify.service" declared.nixboot.systemdBoot.bootedKernel.hookText)
) "hook: ${builtins.toJSON declared.nixboot.systemdBoot.bootedKernel.hookText}")
