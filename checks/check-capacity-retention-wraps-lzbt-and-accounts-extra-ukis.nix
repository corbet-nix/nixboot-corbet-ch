# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  check,
  cfg-capacity-retention,
  ...
}:
(check "capacity-retention/wraps-lzbt-and-accounts-extra-ukis"
  (
    cfg-capacity-retention.boot.lanzaboote.package
    == cfg-capacity-retention.system.build.nixbootLanzabooteRetention
    && cfg-capacity-retention.nixboot.extraEntries.rescue.history.keep == 3
    && cfg-capacity-retention.nixboot.generations.capacity.generationMiB == 64
  )
  "capacity-retention did not render the lzbt wrapper or preserve the declared rescue history budget"
)
