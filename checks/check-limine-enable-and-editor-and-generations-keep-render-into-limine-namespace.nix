# SPDX-License-Identifier: MIT OR Apache-2.0
{
  check,
  cfg-limine,
  cfg-limine-editor-isolation,
  ...
}:
(check "limine/enable-and-editor-and-generations-keep-render-into-limine-namespace"
  (
    cfg-limine.boot.loader.limine.enable == true
    && cfg-limine.boot.loader.limine.enableEditor == true
    && cfg-limine.boot.loader.limine.maxGenerations == 12
  )
  "limine.enable: ${builtins.toJSON cfg-limine.boot.loader.limine.enable}, enableEditor: ${builtins.toJSON cfg-limine.boot.loader.limine.enableEditor}, maxGenerations: ${builtins.toJSON cfg-limine.boot.loader.limine.maxGenerations}"
)

# A plain value check here would be too weak to prove anything: NixOS' own systemd-boot
# module ALSO defaults `editor` to `true` (see loader.editor's own doc: "NixOS defaults this
# true"), so `cfg-limine`'s `loader.editor = true` reading back as `true` would pass whether
# or not nixboot ever wrote it. Race a `mkDefault` (priority 1000) host-level definition
# instead (bound in the outer `let`, `cfg-limine-editor-isolation`): if nixboot's boot.loader
# merge block incorrectly still wrote `systemd-boot.editor = mkOverride 500 ...` for limine
# (e.g. isSystemdBootFamily regressed to always-true), that `mkOverride 500` would beat this
# `mkDefault false` and the result would read back `true`, not `false` -- so this only stays
# green while the write is genuinely scoped away from limine, proving the isolation rather
# than assuming it.
