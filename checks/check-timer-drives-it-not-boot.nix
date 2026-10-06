# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-none-unsigned,
  ...
}:
(check "timer-drives-it-not-boot"
  (
    !(lib.elem "multi-user.target" (
      cfg-none-unsigned.systemd.services."nixboot-extra-entry-rescue".wantedBy or [ ]
    ))
    && lib.elem "timers.target" cfg-none-unsigned.systemd.timers."nixboot-extra-entry-rescue".wantedBy
  )
  "service wantedBy: ${
    builtins.toJSON (cfg-none-unsigned.systemd.services."nixboot-extra-entry-rescue".wantedBy or [ ])
  }, timer wantedBy: ${
    builtins.toJSON cfg-none-unsigned.systemd.timers."nixboot-extra-entry-rescue".wantedBy
  }"
)
