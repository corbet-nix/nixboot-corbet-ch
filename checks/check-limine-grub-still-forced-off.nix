# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-limine, ... }:
(check "limine/grub-still-forced-off" (
  cfg-limine.boot.loader.grub.enable == false
) "got: ${builtins.toJSON cfg-limine.boot.loader.grub.enable}")
