# SPDX-License-Identifier: MIT OR Apache-2.0
{
  pkgs,
  lib,
  evalFor,
  check,
  ...
}:
(check "efitools-alone-installs-efitools-alone"
  (
    let
      cfg = evalFor { nixboot.tools.efitools.enable = true; };
    in
    lib.elem pkgs.efitools cfg.environment.systemPackages
    && !(lib.elem pkgs.sbctl cfg.environment.systemPackages)
    && !(lib.elem pkgs.sbsigntool cfg.environment.systemPackages)
  )
  "tools.efitools.enable did not install efitools on its own, or dragged a signing tool along with it"
)

# --- secureBoot.sbctlCompat: the /etc/sbctl/sbctl.conf write, and the Check 5 branches
# that read it back. sbctl.conf is YAML (sbctl.conf(5)); an earlier draft of this write
# emitted a TOML-shaped `keydir = "..."` that sbctl could not parse at all -- and because
# sbctl exits 0 on a config parse error, the ONLY thing that ever noticed was
# nixboot-verify's own output grep, on a live host, after the fact. So both halves get
# pinned here: that the rendered file is machine-valid (parsed, not eyeballed) and that
# the runtime check still carries a distinct branch for each way it can be wrong. ---
