# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-limine, ... }:
(check "limine/systemd-boot-enable-stays-at-its-own-default" (
  cfg-limine.boot.loader.systemd-boot.enable == false
) "got: ${builtins.toJSON cfg-limine.boot.loader.systemd-boot.enable}")
