# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-limine-editor-isolation, ... }:
(check "limine/does-not-touch-systemd-boot-editor"
  (cfg-limine-editor-isolation.boot.loader.systemd-boot.editor == false)
  "expected the host's own mkDefault false to stand unopposed (nixboot must not write systemd-boot.editor under limine); got: ${builtins.toJSON cfg-limine-editor-isolation.boot.loader.systemd-boot.editor}"
)
