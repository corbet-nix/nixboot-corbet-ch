# SPDX-License-Identifier: MIT OR Apache-2.0
# lib/verify-loader-checks.nix -- nixboot-verify readback checks (loader identity, boot counting, console).
#
# Plain shell-text builder over explicitly passed inputs. Assembled by
# modules/nixboot-verify.nix into the single `nixboot-verify` service
# script; splitting changes no byte of the rendered script.
{
  pkgs,
  lib,
  cfg,
  isSystemdBootFamily,
  isLimine,
  limineReadBack,
}:
''
              # ── Check 1: loader identity, the "masked/enabled loader state" check ──
              # There is no systemd unit representing "which program owns the ESP"
              # the way sleep targets represent sleep policy, so this reads the
              # active stub identity straight off the ESP via bootctl. This is also
              # what catches the wrong-mechanism-still-active case: if the stub
              # bootctl reports does not match loader.program, the UNINTENDED
              # loader silently kept (or regained) control of the ESP.
              #
              # limine is NOT a `bootctl`-family loader at all (see isSystemdBootFamily's own
              # comment), so it gets its own branch below instead of a third `case` arm here: `bootctl
              # status` on a limine-owned ESP reports whatever it finds (nothing limine-related, since
              # limine never touches bootctl's own on-disk state) and would only ever produce a
              # confusing FAIL, not a meaningful one.
              ${lib.optionalString isSystemdBootFamily ''
                if [ -d "$esp" ]; then
                  # Force the machine-readable English diagnostic. `bootctl` emits this warning
                  # from the firmware's LoaderDevicePartUUID versus the mounted ESP; leaving it
                  # locale-dependent would make a security check silently disappear on a host
                  # whose operator chose a non-English console language.
                  status="$(LC_ALL=C ${pkgs.systemd}/bin/bootctl --esp-path="$esp" status 2>/dev/null || true)"
                  case "${cfg.loader.program}" in
                    lanzaboote)
                      if echo "$status" | grep -i 'lanzastub' >/dev/null; then
                        echo "PASS  loader.program = lanzaboote (lanzastub active on $esp)"
                      else
                        echo "FAIL  loader.program = lanzaboote requested, but bootctl status on $esp shows no lanzastub entry"
                        fail=1
                      fi
                      ;;
                    systemd-boot)
                      if grep -Eq 'Product: *systemd-boot' <<< "$status"; then
                        echo "PASS  loader.program = systemd-boot ($esp)"
                      else
                        echo "FAIL  loader.program = systemd-boot requested, but bootctl status on $esp shows no systemd-boot Product line"
                        fail=1
                      fi
                      ;;
                  esac

                  # `bootctl` can see a loader identity on the ESP while firmware actually
                  # booted a different ESP. That is not cosmetic: a future switch updates the
                  # declared ESP while the next boot can still execute stale code from another
                  # one. It also makes a signed-chain claim unverifiable, because the measured
                  # UKI did not come from the declared medium. Fail rather than training an
                  # operator to treat the warning as harmless.
                  if echo "$status" | grep '^WARNING: The boot loader reports a different partition UUID' >/dev/null; then
                    echo "FAIL  loader.espHandoff: firmware reports a different loader-partition UUID than the ESP mounted at $esp -- do not enter a LUKS passphrase until the firmware handoff is recovered and re-verified"
                    fail=1
                  else
                    echo "PASS  loader.espHandoff: firmware loader-partition UUID matches the ESP mounted at $esp"
                  fi
                else
                  echo "SKIP  loader.program: $esp does not exist yet"
                fi
              ''}
              # limine's config search order is FIXED and not configurable: of the two paths this
              # module knows about, "$esp/limine/limine.conf" (where nixpkgs' own installer places it)
              # wins over "$esp/limine.conf", and the loser is ignored SILENTLY -- see loader.program's
              # own doc for the full trap. PASS/FAIL on the winning path's presence; separately WARN
              # (never FAIL -- it is inert today) if the shadowed loser also exists, since it would
              # become the ACTIVE config the instant the winning file ever disappears, with zero
              # warning from limine itself at that moment.
              ${lib.optionalString isLimine ''
                if [ -f "$esp/limine/limine.conf" ]; then
                  echo "PASS  loader.program = limine ($esp/limine/limine.conf exists)"
                else
                  echo "FAIL  loader.program = limine requested, but $esp/limine/limine.conf is missing"
                  fail=1
                fi
                if [ -f "$esp/limine.conf" ]; then
                  echo "WARN  loader.program = limine: $esp/limine.conf ALSO exists -- limine's fixed search order means $esp/limine/limine.conf (checked above) wins today, but this shadowed file would become the ACTIVE config the moment that one disappears, with no warning from limine itself. Remove it."
                fi
              ''}${lib.optionalString cfg.verify.limine ''
                # What the next cold start will find. On trial the ESP names the system before this one on purpose.
                if grep -qw 'nixboot\.trial' /proc/cmdline; then
                  echo "SKIP  verify.limine: this start is on trial, $esp still names the system before it"
                elif system="$(${lib.getExe limineReadBack})"; then
                  echo "PASS  verify.limine: the next start gives $system, its files are whole and its initrd secrets are the ones of today"
                else
                  fail=1
                fi
              ''}
              ${lib.optionalString (cfg.loader.program == "none") ''
                echo "SKIP  loader.program = none, nothing to verify"
              ''}

              # ── Check 1b: boot counting published a path to bless ─────────────
              # Blessing itself deliberately runs only AFTER boot-complete.target. This verifier
              # participates in deciding whether the boot is healthy enough to complete, so it
              # must not demand that blessing has already happened: doing so deadlocks the health
              # gate against its own success condition. The separate nixboot-verify-bless unit,
              # triggered by systemd-bless-boot's OnSuccess below, verifies completion afterwards.
              ${lib.optionalString (cfg.bootCounting.tries != null) ''
                boot_count_path="$(find /sys/firmware/efi/efivars -maxdepth 1 -name 'LoaderBootCountPath-*' -print -quit 2>/dev/null)"
                if [ -n "$boot_count_path" ]; then
                  echo "PASS  bootCounting: firmware published LoaderBootCountPath; completion will be verified after systemd-bless-boot"
                ${lib.optionalString (cfg.loader.efiVariables == "removable") ''
                  else
                    # A removable-media bootstrap enters through EFI/BOOT/BOOT*.EFI, not through
                    # the counted generation UKI itself. Firmware therefore reports no counted
                    # path to bless on that one handoff. Subsequent counted boots publish one.
                    echo "SKIP  bootCounting: removable-media bootstrap reported no LoaderBootCountPath; no counted entry exists to bless on this handoff"
                ''}
                ${lib.optionalString (cfg.loader.efiVariables != "removable") ''
                  else
                    echo "FAIL  bootCounting: firmware published no LoaderBootCountPath for this counted boot, so systemd-bless-boot has no entry to mark good"
                    fail=1
                ''}
                fi
              ''}

              # ── Check 7: console ordering, i.e. what /dev/console actually IS ──
              # A requested console.primary that silently did not take is worse
              # here than anywhere else in this file to miss: the only OTHER way
              # to notice is an initrd prompt (or the emergency shell) landing on
              # the wrong physical port at the NEXT boot -- see console.primary's
              # own description. /proc/cmdline is read back from the RUNNING
              # kernel, not from any config file, so this catches a `mkForce`
              # (or a same-tier but differently-ordered) boot.kernelParams
              # definition elsewhere beating this module's own plain-priority
              # write (see that write's own comment for why kernelParams stays
              # plain rather than `mkOverride 500`) just as surely as it catches
              # a typo. Checks the LAST console= token specifically (not
              # literally the end of the line -- other, non-console kernel
              # params may follow it), because it is the last console= that the
              # kernel makes /dev/console.
              ${lib.optionalString (cfg.console.primary != null) (
                let
                  expectedLast =
                    if cfg.console.primary == "serial" then
                      "console=${cfg.console.serialDevice},${toString cfg.console.serialBaud}"
                    else
                      "console=tty0";
                in
                ''
                  cmdline="$(cat /proc/cmdline 2>/dev/null || true)"
                  actualLast="$(echo "$cmdline" | tr ' ' '\n' | grep '^console=' | tail -n1)"
                  if [ "$actualLast" = "${expectedLast}" ]; then
                    echo "PASS  console.primary = ${cfg.console.primary}: /proc/cmdline's last console= is ${expectedLast}"
                  else
                    echo "FAIL  console.primary = ${cfg.console.primary}: wanted the LAST console= on /proc/cmdline to be '${expectedLast}', got '$actualLast'"
                    fail=1
                  fi
                ''
              )}
              ${lib.optionalString (cfg.console.primary == null) ''
                echo "SKIP  console.primary: not managed by nixboot"
              ''}


''
