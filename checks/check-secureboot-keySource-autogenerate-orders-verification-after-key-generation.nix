# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-sb-autogenerate,
  ...
}:
(check "secureboot/keySource-autogenerate-orders-verification-after-key-generation"
  (
    lib.elem "generate-sb-keys.service" cfg-sb-autogenerate.systemd.services.nixboot-verify.wants
    && lib.elem "generate-sb-keys.service" cfg-sb-autogenerate.systemd.services.nixboot-verify.after
  )
  "nixboot-verify wants=${builtins.toJSON cfg-sb-autogenerate.systemd.services.nixboot-verify.wants}, after=${builtins.toJSON cfg-sb-autogenerate.systemd.services.nixboot-verify.after}"
)
