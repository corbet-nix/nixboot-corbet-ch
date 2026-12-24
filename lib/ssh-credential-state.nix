# SPDX-License-Identifier: MIT OR Apache-2.0
# lib/ssh-credential-state.nix -- two shell functions that judge a sealed SSH host key. The sealing command
# (mk-tpm-ssh-credential.nix) and nixboot-verify's Check 8 share them, so both give the same answer.
{ systemd }:
''
  # Can the TPM of this machine seal now? The exit status of has-tpm2 is the sum of the parts that are missing: 1 is
  # "the firmware does not use the TPM" and does not stop sealing, every other part does.
  tpm_usable() {
    local missing=0
    ${systemd}/bin/systemd-analyze has-tpm2 > /dev/null 2>&1 || missing=$?
    [ $((missing & ~1)) -eq 0 ]
  }

  # Does this credential open without the TPM of this machine? Then it was never sealed (systemd's null key), and
  # everyone who holds the boot medium can open it too. systemd is asked, and not the first bytes of the file: it
  # accepts more than one spelling of the same credential.
  unsealed() {
    ${systemd}/bin/systemd-creds --allow-null --tpm2-device=/nonexistent --name= decrypt "$1" /dev/null > /dev/null 2>&1
  }
''
