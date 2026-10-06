# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  staged,
  check,
  stage,
  pacmanHook,
  ...
}:
(check "stage/pacman-hook-rebuilds-ukis-after-native-boot-updates" (
  staged.environment.etc ? "${pacmanHook}"
  && staged.environment.etc.${pacmanHook}.replaceExisting
  # `source` is the Nix store path, not the hook text. Its basename makes the rendered
  # immutable source observable at eval time; the module's lexical hook text remains the
  # single source used for that path.
  && lib.hasSuffix "-95-nixboot-systemd-boot.hook" (
    toString staged.environment.etc.${pacmanHook}.source
  )
) "NixBoot did not declare the pacman lifecycle hook")
