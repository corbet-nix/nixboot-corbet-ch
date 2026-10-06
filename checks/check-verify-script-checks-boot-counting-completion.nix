# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-boot-counting,
  ...
}:
(check "verify-script-checks-boot-counting-completion"
  (
    lib.hasInfix "LoaderBootCountPath" cfg-boot-counting.systemd.services.nixboot-verify.script
    && !(lib.hasInfix "systemd-bless-boot marked this boot good" cfg-boot-counting.systemd.services.nixboot-verify.script)
    && lib.hasInfix "systemd-bless-boot marked this boot good" cfg-boot-counting.systemd.services.nixboot-verify-bless.script
    &&
      cfg-boot-counting.systemd.services.systemd-bless-boot.unitConfig.OnSuccess
      == "nixboot-verify-bless.service"
    && !(lib.hasInfix "compgen" cfg-boot-counting.systemd.services.nixboot-verify.script)
  )
  "boot-counting verification is not split across pre-completion path validation and post-bless OnSuccess readback"
)

# --- nixboot-verify's OWN unit `path` must actually carry what its script resolves by bare
# name (2026-08-01 incident: findmnt was never on it, so Check 2 could not PASS on ANY
# consumer, ever -- it left zero trace anywhere, discovered only by hand on a live host).
# Reading `.systemd.services.nixboot-verify.path` back is a pure eval-time check (the SAME
# option NixOS actually renders Environment=PATH= from), so this catches the exact class of
# regression -- a check whose external dependency quietly falls off the unit's PATH -- before
# it ever reaches a real host, without needing a VM boot to prove it. util-linux (findmnt,
# Check 2) is unconditional, since Check 2 is never gated behind a tools.*.enable option;
# sbctl/sbsigntool (Checks 5/9) are asserted BOTH ways against the same tools.sbctl.enable /
# tools.sbsigntool.enable flags `environment.systemPackages` already gates them on above, so
# this also proves the two lists can't drift out of sync with each other again.
