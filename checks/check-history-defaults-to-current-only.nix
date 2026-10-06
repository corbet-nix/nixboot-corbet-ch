# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-none-unsigned, ... }:
(check "history-defaults-to-current-only" (
  cfg-none-unsigned.nixboot.extraEntries.rescue.history.keep == 1
) "got: ${builtins.toJSON cfg-none-unsigned.nixboot.extraEntries.rescue.history.keep}")
