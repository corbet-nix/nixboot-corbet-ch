# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  check,
  cfg-none-unsigned,
  ...
}:
(check "register-boot-entry-tool-exposed-unconditionally" (
  cfg-none-unsigned.system.build ? "nixbootRegisterBootEntry"
) "system.build keys: ${builtins.toJSON (builtins.attrNames cfg-none-unsigned.system.build)}")

# --- verify-script proof: the checks this task added are actually IN the rendered
# nixboot-verify script (eval-level proof that the runtime checks exist, without
# executing them -- execution is what the idempotency test below covers separately
# for the boot-entry registrar, and what a real boot would cover for the rest). ---
