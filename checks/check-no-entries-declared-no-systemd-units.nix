# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  evalFor,
  check,
  ...
}:
(check "no-entries-declared/no-systemd-units" (
  let
    cfg = evalFor { };
  in
  !(lib.any (n: lib.hasPrefix "nixboot-extra-entry-" n) (builtins.attrNames cfg.systemd.services))
) "unexpected nixboot-extra-entry- units with zero entries declared")
