# SPDX-License-Identifier: MIT OR Apache-2.0
# lib/verify-esp-checks.nix -- nixboot-verify readback checks (ESP mount, space, foreign paths, generations).
#
# Plain shell-text builder over explicitly passed inputs. Assembled by
# modules/nixboot-verify.nix into the single `nixboot-verify` service
# script; splitting changes no byte of the rendered script.
{
  pkgs,
  lib,
  cfg,
}:
''
              # ── Check 2: ESP mountpoint + label ──
              if command -v findmnt >/dev/null 2>&1 && findmnt -n "$esp" >/dev/null 2>&1; then
                echo "PASS  esp.mountPoint: $esp is mounted"
                ${lib.optionalString (cfg.esp.byLabel != null) ''
                  label="$(findmnt -n -o LABEL "$esp" 2>/dev/null || true)"
                  if [ "$label" = "${cfg.esp.byLabel}" ]; then
                    echo "PASS  esp.byLabel = ${cfg.esp.byLabel}"
                  else
                    echo "FAIL  esp.byLabel: wanted '${cfg.esp.byLabel}', filesystem at $esp reports LABEL='$label'"
                    fail=1
                  fi
                ''}
              else
                echo "FAIL  esp.mountPoint: $esp is not a mountpoint"
                fail=1
              fi

              # ── Check 3: ESP free space vs esp.capacityMiB ──
              ${lib.optionalString (cfg.esp.capacityMiB != null) ''
                if [ -d "$esp" ]; then
                  pcent="$(df --output=pcent "$esp" 2>/dev/null | tail -n1 | tr -d ' %')"
                  if [ -n "$pcent" ]; then
                    if [ "$pcent" -ge 90 ]; then
                      echo "FAIL  esp.capacityMiB: $esp is $pcent% full (declared ${toString cfg.esp.capacityMiB} MiB)"
                      fail=1
                    elif [ "$pcent" -ge 75 ]; then
                      echo "WARN  esp.capacityMiB: $esp is $pcent% full (declared ${toString cfg.esp.capacityMiB} MiB) -- an ESP resize is an image reprovision, plan it now"
                    else
                      echo "PASS  esp.capacityMiB: $esp is $pcent% full"
                    fi
                  else
                    echo "SKIP  esp.capacityMiB: could not read df output for $esp"
                  fi

                  # capacityMiB comes from storage layout's PARTITION geometry. `df --output=size`
                  # reports the formatted filesystem's usable block count instead; FAT metadata
                  # makes that number slightly smaller (a real 512 MiB ESP commonly reports 511
                  # MiB), which used to emit a permanent false drift warning. Keep df for usage,
                  # but compare declared geometry to the mounted block device itself.
                  sourceDevice="$(findmnt -n -o SOURCE "$esp" 2>/dev/null || true)"
                  sizeBytes="$(lsblk --bytes --nodeps --noheadings --output SIZE "$sourceDevice" 2>/dev/null | tr -d '[:space:]')"
                  declaredBytes="$(( ${toString cfg.esp.capacityMiB} * 1024 * 1024 ))"
                  case "$sizeBytes" in
                    "$declaredBytes")
                      echo "PASS  esp.capacityMiB: mounted block device is ${toString cfg.esp.capacityMiB} MiB"
                      ;;
                    ""|*[!0-9]*)
                      echo "SKIP  esp.capacityMiB: could not read block-device geometry for $esp (source '$sourceDevice')"
                      ;;
                    *)
                      echo "WARN  esp.capacityMiB: declared ${toString cfg.esp.capacityMiB} MiB ($declaredBytes bytes), mounted block device reports $sizeBytes bytes -- update the declaration or investigate the mismatch"
                      ;;
                  esac
                fi
              ''}

              # ── Check 4: foreign paths still present -- AND, for anything that
              # looks like an EFI binary (a foreign fallback loader is the common
              # case: EFI/BOOT/BOOTX64.EFI, a vendor rescue stub), actually intact,
              # not merely present. Existence alone is a weaker claim than it
              # looks: a `-e` check is satisfied equally by the real binary and by
              # a zero-byte or truncated file left behind by some other write that
              # failed partway -- present-but-corrupted is a real, closable gap an
              # existence-only check silently misses. PE/COFF images (which every
              # EFI binary is) start with the two bytes "MZ"; checking that plus a
              # non-zero size catches gross corruption without needing a full
              # parse of the executable.
              ${lib.concatMapStringsSep "\n" (p: ''
                if [ -e "$esp/${p}" ]; then
                  ${
                    if lib.hasSuffix ".efi" (lib.toLower p) then
                      ''
                        sz="$(stat -c%s "$esp/${p}" 2>/dev/null || echo 0)"
                        magic="$(head -c2 "$esp/${p}" 2>/dev/null | tr -d '\0')"
                        if [ "$sz" -gt 0 ] && [ "$magic" = "MZ" ]; then
                          echo "PASS  esp.foreignPaths: ${p} present and looks like an intact PE/EFI binary ($sz bytes)"
                        else
                          echo "FAIL  esp.foreignPaths: ${p} exists but is not an intact EFI binary (size=$sz bytes, magic='$magic') -- present-but-corrupted is exactly what an existence-only check misses"
                          fail=1
                        fi
                      ''
                    else
                      ''
                        echo "PASS  esp.foreignPaths: ${p} present"
                      ''
                  }
                else
                  echo "FAIL  esp.foreignPaths: ${p} is MISSING -- something removed a path nixboot promised never to touch or garbage-collect"
                  fail=1
                fi
              '') cfg.esp.foreignPaths}

              # ── Check 6: kept-generation count vs generations.keep ──
              ${lib.optionalString (cfg.loader.program != "none") ''
                count=0
                case "${cfg.loader.program}" in
                  lanzaboote)
                    count="$(find "$esp/EFI/Linux" -maxdepth 1 -name 'nixos-generation-*.efi' 2>/dev/null | wc -l)"
                    ;;
                  systemd-boot)
                    count="$(find "$esp/loader/entries" -maxdepth 1 -name 'nixos-generation-*.conf' 2>/dev/null | wc -l)"
                    ;;
                  limine)
                    # limine has no per-generation FILE to `find` at all -- systemd-boot and
                    # lanzaboote each write one file per kept generation, limine writes ONE
                    # limine.conf containing every generation as a menu entry instead (see
                    # nixpkgs' own limine-install.py, `generate_config_entry`). Count menu-entry
                    # title lines instead: each generation renders as "/+...Generation <N>" at
                    # whatever menu depth that generation's own specialisation count puts it at
                    # (1-3 leading slashes, an optional "+" marking the default), always ending
                    # the line in "Generation <N>" with nothing after it -- a specialisation's own
                    # "Default"/"+Default" sub-entries never match this pattern, so this counts
                    # generations, not every menu line.
                    count="$(grep -cE '^/+\+?Generation [0-9]+$' "$esp/limine/limine.conf" 2>/dev/null || true)"
                    ;;
                esac
                if [ "$count" -gt 0 ]; then
                  if [ "$count" -le ${toString cfg.generations.keep} ]; then
                    echo "PASS  generations.keep: $count generation(s) on $esp, limit ${toString cfg.generations.keep}"
                  else
                    echo "FAIL  generations.keep: $count generation(s) on $esp, over the declared limit ${toString cfg.generations.keep} -- check for a plain-priority configurationLimit definition elsewhere beating nixboot's mkOverride 500"
                    fail=1
                  fi
                else
                  echo "SKIP  generations.keep: no generation entries found under $esp yet"
                fi
              ''}


''
