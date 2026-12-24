# SPDX-License-Identifier: MIT OR Apache-2.0
# Build a host-side maintainer for the systemd-stub global credential consumed by initrd and
# nixrescue sshd. It contains no host identity at build time: the successful, passphrase-unlocked
# host generates an Ed25519 key and seals it to its own TPM/PCR state at runtime.
{
  pkgs,
  name ? "host",
  espMountPoint ? "/boot",
  credentialName ? "nixboot-initrd-hostkey",
  pcrs ? [ 7 ],
  tpm2Device ? "auto",
}:

assert builtins.match "[A-Za-z0-9._-]+" name != null;
assert builtins.match "[A-Za-z0-9._-]+" credentialName != null;
assert pcrs != [ ];

let
  inherit (pkgs) lib;
  pcrsArg = lib.concatMapStringsSep "," toString pcrs;
in
pkgs.writeShellApplication {
  name = "nixboot-seal-${name}-ssh-credential";
  runtimeInputs = [
    pkgs.coreutils
    pkgs.diffutils
    pkgs.findutils
    pkgs.openssh
    pkgs.systemd
  ];
  text = ''
    set -euo pipefail
    umask 077

    credential_name=${lib.escapeShellArg credentialName}
    tpm_device=${lib.escapeShellArg tpm2Device}
    esp=${lib.escapeShellArg espMountPoint}
    credential_dir="$esp/loader/credentials"
    credential="$credential_dir/$credential_name.cred"
    public_key="$credential_dir/$credential_name.pub"
    new_credential="$credential_dir/.$credential_name.cred.new"

    ${import ./ssh-credential-state.nix { inherit (pkgs) systemd; }}

    # Without a TPM that seals there is no safe place for a host key, so there is no remote unlock. That is a state
    # and not a failure: the console prompt works, and neither a boot nor a switch may stop here.
    remote_unlock_off() {
      echo "nixboot: $1. Unlocking over SSH in the initrd is OFF until the TPM is back; use the console. No new host key was stored."
      if [ -f "$credential" ]; then
        echo "nixboot: the sealed SSH host key was left alone. It works again, with the same fingerprint, when the TPM comes back unchanged."
      fi
      exit 0
    }

    # Everyone who ever held this boot medium can read a key that was never sealed. It goes at once, with or without
    # a TPM, and its public half with it, because nobody may pin it any more. The public half goes first: a run that
    # is cut off in between still finds the credential the next time.
    rm -f "$new_credential"
    if [ -f "$credential" ] && unsealed "$credential"; then
      echo "nixboot: REMOVING an SSH host key that was never sealed: everyone who held the boot medium could read it. Do not trust this fingerprint, and delete it wherever it is pinned:"
      ssh-keygen -lf "$public_key" || true
      rm -f "$public_key" "$credential"
      sync -f "$credential_dir"
    fi

    tpm_usable || remote_unlock_off "there is no usable TPM 2.0"

    tmpdir=$(mktemp -d -p /run nixboot-ssh-credential.XXXXXX)
    cleanup() {
      find "$tmpdir" -type f -exec shred -u {} \; 2>/dev/null || true
      rmdir "$tmpdir" 2>/dev/null || true
    }
    trap cleanup EXIT

    # Existence is not enough: PCR changes make an old blob undecryptable. One real self-test per
    # boot either proves the credential or triggers one controlled reseal; there is no retry loop.
    if [ -f "$credential" ] \
      && systemd-creds decrypt --tpm2-device="$tpm_device" --name="$credential_name" \
        "$credential" "$tmpdir/current" >/dev/null 2>&1; then
      ssh-keygen -y -f "$tmpdir/current" > "$tmpdir/current.pub"
      if [ ! -f "$public_key" ] \
        || ! cmp -s "$tmpdir/current.pub" "$public_key"; then
        install -m0644 "$tmpdir/current.pub" "$public_key"
      fi
      echo "nixboot: TPM-sealed SSH credential matches the current PCR state"
      ssh-keygen -lf "$public_key"
      exit 0
    fi

    # Generate a new per-device identity only after the encrypted host has booted successfully.
    # Seal with tpm2 and never with auto-initrd: that one writes the null key, with nothing but a warning, when there
    # is no TPM and also when the TPM does not answer.
    ssh-keygen -t ed25519 -N "" -C "$credential_name" -f "$tmpdir/key" -q
    systemd-creds encrypt \
      --with-key=tpm2 \
      --tpm2-device="$tpm_device" \
      --tpm2-pcrs=${lib.escapeShellArg pcrsArg} \
      --name="$credential_name" \
      "$tmpdir/key" "$tmpdir/sealed" ||
      remote_unlock_off "the TPM did not seal a new SSH host key"

    # Write the replacement beside the live credential and rename it only after the fsync succeeded, so a failure
    # cannot destroy the last valid blob.
    mkdir -p "$credential_dir"
    install -m0600 "$tmpdir/sealed" "$new_credential"
    sync -f "$new_credential"
    mv -f "$new_credential" "$credential"
    install -m0644 "$tmpdir/key.pub" "$public_key"
    sync -f "$credential_dir"

    echo "nixboot: generated a new TPM/PCR-bound SSH identity; pin this fingerprint:"
    ssh-keygen -lf "$public_key"
  '';
}
