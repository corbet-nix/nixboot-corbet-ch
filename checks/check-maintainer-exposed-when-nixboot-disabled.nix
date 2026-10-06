# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  check,
  cfg-disabled-still-exposes-maintainer,
  ...
}:
(check "maintainer-exposed-when-nixboot-disabled"
  (cfg-disabled-still-exposes-maintainer.system.build.extraEntryMaintainers ? "rescue")
  "system.build.extraEntryMaintainers keys: ${builtins.toJSON (builtins.attrNames cfg-disabled-still-exposes-maintainer.system.build.extraEntryMaintainers)}"
)
