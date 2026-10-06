# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  staged,
  check,
  collectUnit,
  ...
}:
(check "collect/runs-independently-of-staging" (
  staged.systemd.services ? "${collectUnit}"
  && !(staged.systemd.services.${collectUnit} ? "after")
  && !(staged.systemd.services.${collectUnit} ? "wantedBy")
  # Nothing a staging run produces may be required to collect.
  && !(lib.hasInfix "mkinitcpio" staged.systemd.services.${collectUnit}.script)
  && !(lib.hasInfix "staging_dir" staged.systemd.services.${collectUnit}.script)
) "the collect unit must not depend on staging, its build, or its staging directory")
