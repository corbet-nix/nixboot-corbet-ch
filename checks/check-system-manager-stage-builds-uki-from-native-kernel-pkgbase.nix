# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  staged,
  check,
  stage,
  ...
}:
(check "stage/builds-uki-from-native-kernel-pkgbase"
  (
    lib.hasInfix "/usr/lib/modules/*" staged.systemd.services.${stage}.script
    && lib.hasInfix "/usr/bin/mkinitcpio --kernel" staged.systemd.services.${stage}.script
    && lib.hasInfix "--uki" staged.systemd.services.${stage}.script
    && lib.hasInfix "-S autodetect" staged.systemd.services.${stage}.script
    && lib.hasInfix "/var/tmp/nixboot-systemd-boot" staged.systemd.services.${stage}.script
    && lib.hasInfix "no ESP files were changed" staged.systemd.services.${stage}.script
    && lib.hasInfix "required_bytes" staged.systemd.services.${stage}.script
    && lib.hasInfix "collect_stale_ukis" staged.systemd.services.${stage}.script
    && lib.hasInfix "stale NixBoot UKI artifact(s)" staged.systemd.services.${stage}.script
    && lib.hasInfix "\"$linux_dir/$prefix-\"*.efi" staged.systemd.services.${stage}.script
  )
  "stage script does not render the native mkinitcpio UKI, ESP-capacity, and stale-artifact collection contract"
)

# The ordering defect this replaced: collection ran only AFTER a successful staging, so a full
# ESP could not be staged into and the garbage that would free it could not be collected. The
# assertion is positional on purpose -- "the script mentions collection somewhere" was already
# true of the broken version.
# Matches the bare CALL statement, not `collect_stale_ukis() {`. The function definition is
# necessarily in this prefix too, so a substring test on the name alone passes even with the
# call deleted -- verified by deleting it and watching the weaker assertion stay green.
