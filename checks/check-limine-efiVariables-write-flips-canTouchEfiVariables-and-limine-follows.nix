# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-limine-write, ... }:
(check "limine/efiVariables-write-flips-canTouchEfiVariables-and-limine-follows"
  (
    cfg-limine-write.boot.loader.efi.canTouchEfiVariables == true
    && cfg-limine-write.boot.loader.limine.efiInstallAsRemovable == false
  )
  "canTouchEfiVariables: ${builtins.toJSON cfg-limine-write.boot.loader.efi.canTouchEfiVariables}, efiInstallAsRemovable: ${builtins.toJSON cfg-limine-write.boot.loader.limine.efiInstallAsRemovable}"
)

# --- limine: verify-script gains a limine-shaped Check 1 / Check 6, never the bootctl one -
# "lanzastub" / "Product: *systemd-boot" are Check 1's bootctl-based detection strings,
# gated on isSystemdBootFamily -- their absence proves that whole block was skipped for a
# limine host, not merely that a limine-specific branch was ALSO added alongside it. (Check
# 6, tested separately below, legitimately renders `case "limine" in` for its OWN
# generation-count logic, so that substring is not a valid thing to assert absent here.)
