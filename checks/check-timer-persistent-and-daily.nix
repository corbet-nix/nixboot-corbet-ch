# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-none-unsigned, ... }:
(check "timer-persistent-and-daily"
  (
    cfg-none-unsigned.systemd.timers."nixboot-extra-entry-rescue".timerConfig.Persistent == true
    && cfg-none-unsigned.systemd.timers."nixboot-extra-entry-rescue".timerConfig.OnUnitActiveSec == "1d"
  )
  "timerConfig: ${
    builtins.toJSON cfg-none-unsigned.systemd.timers."nixboot-extra-entry-rescue".timerConfig
  }"
)

# --- exposed unconditionally, even with nixboot.enable = false (CI buildability) ---
