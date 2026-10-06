# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-sb-stable,
  ...
}:
(check "verify-script-has-a-branch-for-an-unparseable-sbctl-conf"
  (lib.hasInfix "sbctl returned no status at all" cfg-sb-stable.systemd.services.nixboot-verify.script)
  "nixboot-verify has no branch for the one sbctl failure mode that exits 0 -- an unparseable /etc/sbctl/sbctl.conf"
)

# `installed` is decided by sbctl purely on the keydir PATH existing, so an empty or
# half-populated bundle satisfies it just as happily as a real one. Without this branch
# Check 5 would go green on a host whose signing key is simply gone.
