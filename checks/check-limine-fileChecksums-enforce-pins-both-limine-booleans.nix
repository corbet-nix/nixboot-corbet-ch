# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-limine-checksums-enforce, ... }:
(check "limine/fileChecksums-enforce-pins-both-limine-booleans"
  (
    cfg-limine-checksums-enforce.boot.loader.limine.validateChecksums == true
    && cfg-limine-checksums-enforce.boot.loader.limine.panicOnChecksumMismatch == true
    # nixpkgs ties enrollConfig's default to panicOnChecksumMismatch; the docs promise the
    # config hash is enrolled under "enforce", so a nixpkgs change here must fail loudly.
    && cfg-limine-checksums-enforce.boot.loader.limine.enrollConfig == true
  )
  "validateChecksums: ${builtins.toJSON cfg-limine-checksums-enforce.boot.loader.limine.validateChecksums}, panicOnChecksumMismatch: ${builtins.toJSON cfg-limine-checksums-enforce.boot.loader.limine.panicOnChecksumMismatch}, enrollConfig: ${builtins.toJSON cfg-limine-checksums-enforce.boot.loader.limine.enrollConfig}"
)

# The fixture sets host-level `mkDefault false` for both booleans, so this only stays green
# while nixboot's `mkOverride 500` writes really win.
