# SPDX-License-Identifier: MIT OR Apache-2.0
{
  pkgs,
  lib,
  check,
  pathNames,
  cfg-sb-stable,
  ...
}:
(check "verify-path-includes-sbctl-and-sbsigntool-when-secureBoot-enabled" (
  lib.elem pkgs.sbctl cfg-sb-stable.systemd.services.nixboot-verify.path
  && lib.elem pkgs.sbsigntool cfg-sb-stable.systemd.services.nixboot-verify.path
) "nixboot-verify path: ${builtins.toJSON (pathNames cfg-sb-stable)}")

# --- tools.* is three INDEPENDENT decisions, not one lumped toggle. sbctl and sbsigntool
# default from secureBoot.enable because a signing host always wants both; efitools does
# not, because it inspects the firmware's own NVRAM and is wanted (or not) for reasons a
# signing posture cannot predict -- see its option doc. That asymmetry is easy to
# "tidy up" into a single tools.enable by someone who reads the three options and not the
# reasons, so both halves are pinned: efitools stays OFF on a Secure Boot host that never
# asked for it, and a host that asks for ONLY efitools gets ONLY efitools -- no sbctl, no
# sbsigntool, and no need to turn on secureBoot.enable to reach an NVRAM-backup tool. ---
