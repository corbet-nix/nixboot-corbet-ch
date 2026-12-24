# SPDX-License-Identifier: MIT OR Apache-2.0
# The SSH host key for remote unlock when there is no TPM, when the TPM fails and when it comes back. This needs no
# virtual machine: systemd-creds is the real one and talks to a software TPM, which is an ordinary process. Only the
# question "is there a TPM" has a stand-in, because systemd-analyze looks for the answer in /sys.
{
  pkgs,
  lib,
  cfg-remoteunlock-tpm2,
  ...
}:
let
  name = "nixboot-initrd-hostkey";

  systemd = pkgs.runCommand "systemd-with-a-chosen-tpm" { } ''
    mkdir -p $out/bin
    ln -s ${pkgs.systemd}/bin/systemd-creds $out/bin/
    cp ${pkgs.writeShellScript "systemd-analyze" ''
      [ "$*" = has-tpm2 ] || exit 64
      exit "$(${pkgs.coreutils}/bin/cat "$HAS_TPM2")"
    ''} $out/bin/systemd-analyze
  '';
  chosen = pkgs // {
    inherit systemd;
  };

  seal = import ../lib/mk-tpm-ssh-credential.nix {
    pkgs = chosen;
    name = "test";
    espMountPoint = "esp";
  };

  verify = pkgs.writeShellScript "verify" (
    ''
      set -uo pipefail
      fail=0
    ''
    + import ../lib/verify-secure-checks.nix {
      pkgs = chosen;
      inherit lib;
      cfg = {
        secureBoot.sbctlCompat = false;
        extraEntries = { };
      };
      sbctlConfWritten = false;
      ru = {
        enable = true;
        tpm2.device = "auto";
      };
      sshPackage = pkgs.openssh;
      credName = name;
      credEspPath = "esp/loader/credentials/${name}.cred";
      pubEspPath = "esp/loader/credentials/${name}.pub";
    }
    + ''
      exit "$fail"
    ''
  );

  # What the evaluated initrd asks before it starts sshd, with its two credential directories inside this build.
  initrdConditions = map (lib.replaceStrings
    [ "%d/" "/run/credentials/@encrypted/" ]
    [ "loaded/" "delivered/" ]
  ) (lib.toList cfg-remoteunlock-tpm2.boot.initrd.systemd.services.sshd.serviceConfig.ExecCondition);
in
pkgs.runCommand "nixboot-ssh-credential-states"
  {
    nativeBuildInputs = [
      pkgs.fakeroot
      pkgs.openssh
      pkgs.swtpm
      pkgs.tpm2-tools
    ];
  }
  ''
    export HAS_TPM2=$PWD/has-tpm2 SYSTEMD_TPM2_DEVICE=swtpm:path=$PWD/tpm.sock
    export TPM2TOOLS_TCTI=$SYSTEMD_TPM2_DEVICE
    credential=esp/loader/credentials/${name}.cred
    public_key=esp/loader/credentials/${name}.pub
    mkdir run esp tpmstate

    # The command keeps its plaintext copy in /run, which a build does not have.
    sed "s|-p /run |-p $PWD/run |" ${seal}/bin/nixboot-seal-test-ssh-credential > seal
    grep -qF -- "-p $PWD/run " seal
    chmod +x seal

    failed=0
    check() {
      if "''${@:2}"; then
        echo "ok      $1"
      else
        echo "FAILED  $1"
        failed=$((failed + 1))
      fi
    }
    not() { ! "$@"; }

    # systemd-creds does the work itself only for root; everybody else is sent to a service.
    creds() { fakeroot -- ${pkgs.systemd}/bin/systemd-creds "$@"; }
    opens_without_tpm() { creds --allow-null --tpm2-device=/nonexistent --name= decrypt "$1" /dev/null 2> /dev/null; }
    opens_with_tpm() { creds --refuse-null --name=${name} decrypt "$1" /dev/null 2> /dev/null; }
    # First systemd opens the delivered credential by its own rules (LoadCredentialEncrypted=), then every condition
    # of the unit has to hold.
    initrd_starts_sshd() {
      rm -rf delivered loaded
      mkdir delivered loaded
      cp "$1" delivered/${name}
      creds --name=${name} decrypt delivered/${name} loaded/${name} 2> /dev/null || return 1
      ${lib.concatMapStringsSep "\n      " (
        condition: "fakeroot -- sh -c ${lib.escapeShellArg condition} > /dev/null 2>&1 || return 1"
      ) initrdConditions}
    }

    # A TPM as the firmware leaves it: PCR 7 has been extended once, with the same value at every start.
    tpm_on() {
      swtpm socket --tpm2 --daemon --pid file=tpm.pid --tpmstate dir=tpmstate --flags startup-clear \
        --server type=unixio,path=tpm.sock --ctrl type=unixio,path=tpm.sock.ctrl
      tpm2_pcrextend 7:sha256=1111111111111111111111111111111111111111111111111111111111111111
      echo 0 > has-tpm2
    }
    # Switched off in the firmware: no driver finds it (2), and the firmware does not use it either (1).
    tpm_off() {
      if [ -e tpm.pid ]; then
        local pid
        pid=$(cat tpm.pid)
        kill "$pid"
        for _ in $(seq 100); do
          kill -0 "$pid" 2> /dev/null || break
          sleep 0.1
        done
        rm -f tpm.pid tpm.sock tpm.sock.ctrl
      fi
      echo 3 > has-tpm2
    }

    medium() { find esp -type f -exec sha256sum {} + | sort -k2; }
    unchanged() { [ "$(medium)" = "$before" ]; }
    nothing_in() { [ -z "$(find "$1" -type f)" ]; }
    succeeded() { [ "$status" -eq 0 ]; }
    said() { grep -qF -- "$1" log; }
    # The PATH is empty on purpose: the command must bring every tool along.
    run_seal() {
      before=$(medium)
      status=0
      fakeroot -- sh -c 'PATH=/nonexistent exec ./seal' > log 2>&1 || status=$?
      sed 's/^/          | /' log
    }
    run_verify() {
      status=0
      fakeroot -- ${verify} > log 2>&1 || status=$?
      grep remoteUnlock log | sed 's/^/          | /'
    }
    off="over SSH in the initrd is OFF"

    # What the command used to leave behind without a TPM, in every spelling that systemd reads.
    never_sealed() {
      rm -rf esp/loader lost lost.pub
      mkdir -p esp/loader/credentials
      ssh-keygen -q -t ed25519 -N "" -C ${name} -f lost
      creds --with-key=null --name=${name} encrypt lost lost.cred 2> /dev/null
      case $1 in
        "as written") cat lost.cred ;;
        "in the URL-safe alphabet") tr '+/' '-_' < lost.cred ;;
        "with spaces") sed 's/./& /g' lost.cred ;;
      esac > $credential
      cp lost.pub $public_key
    }

    real=0
    ${pkgs.systemd}/bin/systemd-analyze has-tpm2 > /dev/null || real=$?
    if [ ! -e /sys/class/tpmrm ]; then
      check "the real has-tpm2 names more than the firmware when there is no TPM" [ $((real & ~1)) -ne 0 ]
    fi

    tpm_off
    run_seal
    check "no TPM, empty medium: succeeds" succeeded
    check "no TPM, empty medium: stores nothing" nothing_in esp
    check "no TPM, empty medium: says that remote unlock is off" said "$off"
    run_verify
    check "no TPM, empty medium: the verifier says so too" said "$off"
    check "no TPM, empty medium: the verifier does not fail" succeeded

    tpm_on
    run_seal
    check "first start with a TPM: succeeds" succeeded
    check "first start with a TPM: stores the credential and its public key" [ "$(medium | wc -l)" -eq 2 ]
    check "first start with a TPM: the credential opens with the TPM" opens_with_tpm $credential
    check "first start with a TPM: and not without it" not opens_without_tpm $credential
    check "first start with a TPM: leaves no plaintext key in /run" nothing_in run
    check "first start with a TPM: the initrd starts sshd" initrd_starts_sshd $credential
    run_verify
    check "first start with a TPM: the verifier passes it" said "PASS  remoteUnlock"

    for missing in 0 1; do
      echo $missing > has-tpm2
      run_seal
      check "next start, has-tpm2 answers $missing: the same key" unchanged
      check "next start, has-tpm2 answers $missing: opened with the TPM" said "matches the current PCR state"
    done
    for missing in 2 3 11 31; do
      echo $missing > has-tpm2
      run_seal
      check "next start, has-tpm2 answers $missing: no usable TPM" said "there is no usable TPM 2.0"
      check "next start, has-tpm2 answers $missing: the same key" unchanged
    done

    tpm_off
    run_seal
    check "TPM switched off: succeeds" succeeded
    check "TPM switched off: leaves the sealed key alone" unchanged
    check "TPM switched off: says that remote unlock is off" said "$off"
    check "TPM switched off: the initrd does not start sshd" not initrd_starts_sshd $credential
    run_verify
    check "TPM switched off: the verifier says so too" said "$off"
    check "TPM switched off: the verifier does not fail" succeeded

    echo 1 > has-tpm2
    run_seal
    check "TPM there but not answering: succeeds" succeeded
    check "TPM there but not answering: leaves the sealed key alone" unchanged
    check "TPM there but not answering: says that remote unlock is off" said "$off"
    check "TPM there but not answering: leaves no plaintext key in /run" nothing_in run
    rm -rf esp/loader
    run_seal
    check "TPM there but not answering, empty medium: stores nothing" nothing_in esp
    run_verify
    check "TPM there but not answering, empty medium: the verifier warns" said "WARN  remoteUnlock"

    tpm_on
    run_seal
    kept=$(medium)
    tpm_off
    run_seal
    tpm_on
    run_seal
    check "TPM off and on again: the same key, so a pinned fingerprint still holds" [ "$(medium)" = "$kept" ]
    check "TPM off and on again: opened with the TPM" said "matches the current PCR state"
    tpm2_pcrextend 7:sha256=2222222222222222222222222222222222222222222222222222222222222222
    run_seal
    check "PCR 7 changed: a new key" not [ "$(medium)" = "$kept" ]
    check "PCR 7 changed: that opens with the TPM" opens_with_tpm $credential
    check "PCR 7 changed: and not without it" not opens_without_tpm $credential

    for spelling in "as written" "in the URL-safe alphabet" "with spaces"; do
      tpm_off
      never_sealed "$spelling"
      check "never sealed, $spelling: systemd alone would accept it" creds --name=${name} decrypt $credential /dev/null
      check "never sealed, $spelling: the initrd does not start sshd" not initrd_starts_sshd $credential
      run_verify
      check "never sealed, $spelling: the verifier fails it" said "FAIL  remoteUnlock"
      check "never sealed, $spelling: with its exit status" not succeeded
      run_seal
      check "never sealed, $spelling, no TPM: succeeds" succeeded
      check "never sealed, $spelling, no TPM: removes both halves" nothing_in esp
      check "never sealed, $spelling, no TPM: names the lost fingerprint" said "$(ssh-keygen -lf lost.pub)"

      never_sealed "$spelling"
      tpm_on
      run_seal
      check "never sealed, $spelling, TPM back: a new key" not cmp -s lost.pub $public_key
      check "never sealed, $spelling, TPM back: that opens with the TPM" opens_with_tpm $credential
      check "never sealed, $spelling, TPM back: and not without it" not opens_without_tpm $credential
    done

    tpm_off
    never_sealed "as written"
    mv $credential esp/loader/credentials/.${name}.cred.new
    rm $public_key
    run_seal
    check "never sealed, left by a run that was cut off: removed" nothing_in esp

    if [ $failed -ne 0 ]; then
      echo "$failed checks failed"
      exit 1
    fi
    touch $out
  ''
