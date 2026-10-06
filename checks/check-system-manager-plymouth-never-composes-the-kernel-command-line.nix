# SPDX-License-Identifier: MIT OR Apache-2.0
{
  declared,
  plymouth,
  check,
  ...
}:
(check "plymouth/never-composes-the-kernel-command-line" (
  plymouth.nixboot.systemdBoot.kernelCmdline == declared.nixboot.systemdBoot.kernelCmdline
) "cmdline: ${builtins.toJSON plymouth.nixboot.systemdBoot.kernelCmdline}")
