# SPDX-License-Identifier: MIT OR Apache-2.0
{ disabled, check, ... }:
(check "disabled/no-units-or-native-package-selection" (
  disabled.systemd.services == { } && disabled.nixboot.systemdBoot.archPackages == [ ]
) "units: ${builtins.toJSON (builtins.attrNames disabled.systemd.services)}")
