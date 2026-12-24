# SPDX-License-Identifier: MIT OR Apache-2.0
# lib/verify-secure-checks.nix -- nixboot-verify readback checks (sbctl status, sealed SSH key, extraEntries UKIs).
#
# Plain shell-text builder over explicitly passed inputs. Assembled by
# modules/nixboot-verify.nix into the single `nixboot-verify` service
# script; splitting changes no byte of the rendered script.
{
  pkgs,
  lib,
  cfg,
  sbctlConfWritten,
  ru,
  sshPackage,
  credName,
  credEspPath,
  pubEspPath,
}:
''
              # ── Check 5: sbctlCompat -- does a bare `sbctl status` actually work here ──
              # Reads `--json` rather than grepping the human table. The pretty output marks
              # installed with a U+2713 inside an English sentence, so matching it holds the
              # check hostage to both sbctl's phrasing and the unit's locale, whereas
              # "installed": true is sbctl's own machine-readable interface.
              #
              # Three outcomes, deliberately NOT collapsed into one "not installed" branch,
              # because they have three different causes and three different fixes:
              #
              #   no status at all -- /etc/sbctl/sbctl.conf is missing or unparseable. This is
              #     the failure mode nothing else on the host can see, and the reason this
              #     check is written against output rather than exit status: sbctl exits 0
              #     after a config parse error, printing the parse error and no status, so
              #     every other sbctl caller on the box silently gets nothing back and carries
              #     on as if it had asked nothing. Field-proven, not hypothetical -- see the
              #     sbctl.conf write above for the malformed file this branch caught.
              #   installed: false -- the file parses, but the keydir it names does not exist.
              #   installed: true  -- sbctl found the keydir. This is NOT the same claim as
              #     "the PKI is usable": sbctl decides installed purely on the keydir PATH
              #     existing, so an empty or half-populated bundle satisfies it exactly as
              #     happily as a real one. Hence the separate key-material check below, rather
              #     than treating usable key material as implied by this line.
              ${lib.optionalString cfg.secureBoot.sbctlCompat ''
                if command -v sbctl >/dev/null 2>&1; then
                  # sbctl's Landlock setup resolves every configured path before running the
                  # read-only status command. On the first autogenerate boot, pkiBundle/GUID does
                  # not exist until enrollment, so that setup exits before status and emits no
                  # JSON at all. The key generator already needs the same narrowly-scoped bypass;
                  # status is read-only, and nixboot verifies its output below rather than trusting
                  # the sandbox setup as evidence that the PKI exists.
                  sbctl_out="$(sbctl --disable-landlock status --json 2>&1 || true)"
                  if ! echo "$sbctl_out" | grep '"installed"' >/dev/null; then
                    echo "FAIL  secureBoot.sbctlCompat: sbctl returned no status at all -- its config may be missing/unreadable/invalid, or the firmware may not expose usable Secure Boot variables."
                    echo "      sbctl status --json said: $(echo "$sbctl_out" | head -n3 | tr '\n' ' ')"
                    fail=1
                  elif grep -Eq '"installed"[[:space:]]*:[[:space:]]*true' <<< "$sbctl_out"; then
                    echo "PASS  secureBoot.sbctlCompat: sbctl parses /etc/sbctl/sbctl.conf and reports installed"
                    ${lib.optionalString cfg.secureBoot.enable ''
                      if grep -Eq '"secure_boot"[[:space:]]*:[[:space:]]*true' <<< "$sbctl_out"; then
                        echo "PASS  secureBoot.enable: firmware reports Secure Boot enforcement active"
                      else
                        echo "FAIL  secureBoot.enable: the configuration requests Secure Boot, but firmware does not report enforcement active (Setup Mode or disabled/unsupported firmware)."
                        echo "      sbctl status --json said: $(echo "$sbctl_out" | head -n8 | tr '\n' ' ')"
                        fail=1
                      fi
                    ''}
                  else
                    echo "FAIL  secureBoot.sbctlCompat: sbctl parses its config but reports NOT installed -- the keydir that file names does not exist. Check /etc/sbctl/sbctl.conf against secureBoot.pkiBundle."
                    echo "      sbctl status --json said: $(echo "$sbctl_out" | head -n3 | tr '\n' ' ')"
                    fail=1
                  fi
                else
                  echo "SKIP  secureBoot.sbctlCompat: sbctl is not on PATH (tools.sbctl.enable is off) -- nothing to check it with"
                fi
              ''}
              # The teeth the `installed` line above does not have. Gated identically to the
              # /etc/sbctl/sbctl.conf write itself, so it only ever asserts against a bundle
              # this module actually pointed sbctl at. Deliberately outside the `command -v
              # sbctl` guard above: whether the declared key material exists is a fact about
              # the bundle, not about the tool, and stays worth failing on even where
              # tools.sbctl.enable is off. Both halves are checked -- db.key signs, db.pem
              # verifies, and a bundle carrying one without the other is broken for exactly
              # half of what this subsystem does, which is the harder half to notice.
              ${lib.optionalString sbctlConfWritten ''
                sbctl_pki=${lib.escapeShellArg cfg.secureBoot.pkiBundle}
                for f in db/db.key db/db.pem; do
                  if [ -r "$sbctl_pki/keys/$f" ]; then
                    echo "PASS  secureBoot.sbctlCompat: $sbctl_pki/keys/$f is present and readable"
                  else
                    echo "FAIL  secureBoot.sbctlCompat: $sbctl_pki/keys/$f is MISSING -- sbctl still reports itself installed, because that only ever meant the keydir path exists, so an installed-only check sails straight past this: every signature made or checked against this bundle fails."
                    fail=1
                  fi
                done
              ''}

              # ── Check 8: the sealed initrd-SSH host key, i.e. what the NEXT
              # boot's initrd will actually present ── Nothing on the running
              # system records which fingerprint THIS boot's initrd actually
              # served, so
              # this checks the only thing that honestly IS verifiable post-boot
              # without reaching into TPM internals: does the credential
              # nixboot-seal-hostkey left on the ESP still decrypt against the
              # LIVE TPM/PCR state (the exact self-test that service itself runs
              # -- reusing it here is not a new TPM operation, just reading the
              # same answer back, ordered `after` that service so it always runs
              # against a freshly-(re)sealed .cred), and does the decrypted key's
              # fingerprint match the PUBLIC one published for operators to pin.
              # A mismatch there means an operator pinning `${pubEspPath}` would
              # trust the WRONG key on their NEXT initrd-SSH connection --
              # exactly the class of bug this module exists to catch before the
              # next boot, not after.
              ${lib.optionalString ru.enable ''
                # Decrypting proves nothing about a key that was never sealed: without a TPM
                # systemd opens that one as well. So this is asked first. No usable TPM is a
                # WARN and not a FAIL: remote unlock is off, and no boot setting declined.
                ${import ./ssh-credential-state.nix { inherit (pkgs) systemd; }}
                cred="${credEspPath}"
                pub="${pubEspPath}"
                if [ -f "$cred" ] && unsealed "$cred"; then
                  echo "FAIL  remoteUnlock: $cred was NEVER SEALED -- it opens without the TPM, so everyone who held the boot medium can read the private SSH host key. The initrd refuses it. Never pin $pub; restarting nixboot-seal-hostkey removes both"
                  fail=1
                elif ! tpm_usable; then
                  echo "WARN  remoteUnlock: there is no usable TPM 2.0 -- unlocking over SSH in the initrd is OFF until the TPM is back. No key is made meanwhile, and a sealed one is left alone"
                elif [ -f "$cred" ]; then
                  tmpkey="$(mktemp -t nixboot-verify-hostkey-XXXXXX)"
                  if ${pkgs.systemd}/bin/systemd-creds decrypt --tpm2-device=${ru.tpm2.device} --name=${credName} "$cred" "$tmpkey" >/dev/null 2>&1; then
                    if [ -f "$pub" ]; then
                      sealed_fp="$(${sshPackage}/bin/ssh-keygen -y -f "$tmpkey" 2>/dev/null | ${sshPackage}/bin/ssh-keygen -lf - 2>/dev/null)"
                      published_fp="$(${sshPackage}/bin/ssh-keygen -lf "$pub" 2>/dev/null)"
                      if [ -n "$sealed_fp" ] && [ "$sealed_fp" = "$published_fp" ]; then
                        echo "PASS  remoteUnlock: sealed initrd SSH host key decrypts and matches the published fingerprint at $pub"
                      else
                        echo "FAIL  remoteUnlock: sealed credential decrypts, but its fingerprint ('$sealed_fp') does not match the published $pub ('$published_fp') -- an operator pinning $pub would trust the WRONG key on their next initrd-SSH connect"
                        fail=1
                      fi
                    else
                      echo "WARN  remoteUnlock: $cred decrypts fine but $pub is missing -- an operator has no fingerprint to pin for the next initrd-SSH connect"
                    fi
                  else
                    echo "WARN  remoteUnlock: $cred does not decrypt against the CURRENT TPM/PCR state -- EXPECTED exactly once, right after Secure Boot key enrollment (PCR 7 changes then); nixboot-seal-hostkey runs before this check and should already have re-sealed it THIS boot -- if this persists across a SECOND boot in a row, investigate rather than assume self-heal"
                  fi
                  shred -u "$tmpkey" 2>/dev/null || rm -f "$tmpkey"
                else
                  echo "WARN  remoteUnlock: $cred does not exist although the TPM is there -- unlocking over SSH in the initrd is OFF. nixboot-seal-hostkey runs before this check; its log says why it stored no key"
                fi
              ''}
              ${lib.optionalString (!ru.enable) ''
                echo "SKIP  remoteUnlock: not managed by nixboot"
              ''}

              # ── Check 9: extraEntries -- the placed UKI exists under its
              # declared name, and, if signed, verifies against the enrolled db
              # key. This is the same "requesting a setting is not evidence it
              # took" contract Check 1-8 already enforce, applied to
              # nixboot.extraEntries: the maintainer unit ran on a TIMER (never a
              # boot/switch dependency, see modules/extra-entries.nix), so nothing
              # else in this system ever confirms it actually succeeded.
              ${lib.concatStringsSep "\n" (
                lib.mapAttrsToList (extraName: entry: ''
                  ef="$esp/EFI/Linux/${entry.espFileName}"
                  if [ -f "$ef" ]; then
                    echo "PASS  extraEntries.${extraName}: $ef exists"
                    ${lib.optionalString entry.sign.enable ''
                      if command -v sbverify >/dev/null 2>&1; then
                        if sbverify --cert "${
                          lib.escapeShellArg (
                            if entry.sign.pkiBundle != null then "${entry.sign.pkiBundle}/keys/db/db.pem" else "/dev/null"
                          )
                        }" "$ef" >/dev/null 2>&1; then
                          echo "PASS  extraEntries.${extraName}: signature verifies against the enrolled db key"
                        else
                          echo "FAIL  extraEntries.${extraName}: $ef does NOT verify against ${
                            lib.escapeShellArg (
                              if entry.sign.pkiBundle != null then
                                "${entry.sign.pkiBundle}/keys/db/db.pem"
                              else
                                "(no pkiBundle declared)"
                            )
                          }"
                          fail=1
                        fi
                      else
                        echo "SKIP  extraEntries.${extraName}: sbverify not on PATH (tools.sbsigntool.enable is off) -- cannot check the signature"
                      fi
                    ''}
                  else
                    echo "FAIL  extraEntries.${extraName}: declared UKI $ef is MISSING"
                    fail=1
                  fi
                '') cfg.extraEntries
              )}
              ${lib.optionalString (cfg.extraEntries == { }) ''
                echo "SKIP  extraEntries: none declared"
              ''}

''
