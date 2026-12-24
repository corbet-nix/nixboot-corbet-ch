# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-remoteunlock-tpm2,
  ...
}:
# A switch starts the changed units one by one, in no fixed order. Ordering alone holds a start back only for a unit
# that already has a job, so the verifier has to pull the seal service in as well. It must not require it: a seal that
# failed may not hide the other checks.
let
  seal = "nixboot-seal-hostkey.service";
  verify = cfg-remoteunlock-tpm2.systemd.services.nixboot-verify;
in
(check "remoteunlock/verify-waits-for-the-seal-service"
  (
    lib.elem seal verify.wants
    && lib.elem seal verify.after
    && !(lib.elem seal (verify.requires ++ verify.requisite ++ verify.bindsTo))
  )
  "wants: ${builtins.toJSON verify.wants}, after: ${builtins.toJSON verify.after}, requires: ${builtins.toJSON verify.requires}"
)
