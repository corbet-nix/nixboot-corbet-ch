# SPDX-License-Identifier: MIT OR Apache-2.0
# modules/nixboot-remote.nix -- headless initrd SSH with a TPM2-sealed identity.
#
# Composed into modules/nixboot.nix via `imports` (same `options.nixboot`
# namespace). Owns `remoteUnlock.*` and the initrd wiring: common NIC/sshd
# setup plus the TPM2-sealed systemd-credential key delivery (built with
# lib/mk-tpm-ssh-credential.nix, the runtime producer shared with the
# system-manager rescue consumers).
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nixboot;
  facts = import ../lib/boot-facts.nix {
    inherit lib cfg;
    nsImages = config.nixstorage.layout.images or { };
    sshPackage = config.programs.ssh.package;
  };
  inherit (facts) ru credName credEspPath hostKeyCredPath pubEspPath sshPackage;
  # Shared runtime producer for both NixOS initrd SSH and system-manager rescue consumers.
  tpmSshCredentialMaintainer = import ../lib/mk-tpm-ssh-credential.nix {
    inherit pkgs;
    name = "initrd";
    espMountPoint = cfg.esp.mountPoint;
    credentialName = credName;
    pcrs = ru.tpm2.pcrs;
    tpm2Device = ru.tpm2.device;
  };
  # The initrd's own systemd: its libraries are in the initrd already.
  initrdSystemdCreds = "${config.boot.initrd.systemd.package}/bin/systemd-creds";
in
{
  options.nixboot = {
    ## ── Remote unlock (TPM-gated initrd SSH for an in-initrd secret prompt) ──
    remoteUnlock = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Does this host need an in-initrd passphrase prompt answered over SSH, because
          nobody can type it at a console? Brings a NIC up in the initrd
          and runs sshd there: `ssh root@<host>` (a key in
          `remoteUnlock.authorizedKeys`) and hand the secret to systemd's
          own password agent, then boot proceeds. Off by default -- unlike
          nixnas, where this is mandatory because the appliance is ALWAYS
          headless, nixboot targets hosts generically and has no way to
          know a given host even blocks on an initrd secret in the first
          place. Where IPMI-SOL or a physical console covers the unlock
          instead, leave this off.
        '';
      };

      authorizedKeys = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = ''
          SSH public keys allowed to answer the initrd prompt. A
          DELIBERATELY SEPARATE list from any running-system sshd config
          this host declares elsewhere: nixboot does not own the running
          system's admin/auth surface any more than it owns kernel
          packaging (see the header SCOPE note) -- whoever composes
          nixboot alongside their own `services.openssh` /
          `users.users.root.openssh.authorizedKeys` is responsible for
          keeping the two lists in sync BY HAND, if that is even the
          intent (nixnas instead reuses ONE list, `nixnas.admin.authorizedKeys`,
          for both, because nixnas, unlike nixboot, already owns that whole
          admin surface). Initrd sshd is
          key-only; leaving this empty while `remoteUnlock.enable = true`
          means literally nothing can ever answer the prompt over the
          network, asserted below.
        '';
      };

      tpm2 = {
        pcrs = lib.mkOption {
          type = lib.types.listOf lib.types.ints.unsigned;
          default = [ 7 ];
          description = ''
            Which TPM2 PCRs the initrd-SSH host-key seal is bound to,
            passed straight through as `--tpm2-pcrs=` to `systemd-creds
            encrypt` / `decrypt`. The default, PCR 7 (Secure Boot state),
            is what the self-healing reseal logic in
            `nixboot-seal-hostkey` (below) is WRITTEN AGAINST: PCR 7 is
            stable across kernel/UKI updates but changes EXACTLY ONCE, at
            Secure Boot key enrollment (`nixboot-enroll-sb`), and the
            whole self-test-then-reseal design exists to survive that one
            change cleanly without a stale credential permanently
            bricking the unlock path (see the incident this whole
            self-heal exists to prevent, cited on `nixboot-seal-hostkey`
            below). Pointing this at a different PCR set is mechanically
            supported, but the "changes once, at enrollment" reasoning
            throughout this file is specifically about PCR 7 -- verify it
            still holds for whatever set you pick.

            This policy protects only the SSH host identity. Nixboot has no
            TPM disk-unlock path and never releases a LUKS key.
          '';
        };

        device = lib.mkOption {
          type = lib.types.str;
          default = "auto";
          description = ''
            The `--tpm2-device=` value passed to `systemd-creds
            encrypt`/`decrypt` when sealing or verifying the initrd-SSH
            host key. `auto` picks the one TPM2 device present -- true of
            every host this was evidenced against; override only for a
            multi-TPM or TPM-passthrough setup where more than one device
            could otherwise match.
          '';
        };
      };
    };
  };
  config = lib.mkIf cfg.enable (lib.mkMerge [
        ## ── Remote unlock: common initrd wiring (NIC up + sshd, either path) ──
        (lib.mkIf ru.enable {
          # Bring networking up in the initrd, then run sshd there for the
          # unlock hand-off. Neither of these is a `boot.loader.*` write, so
          # the priority-discipline note at the top of this file (mkOverride
          # 500 for loader options) does not apply -- plain `=` is correct
          # here the same way it now is for boot.kernelParams's sibling
          # console.primary wiring above (see that write's own comment: a
          # LIST-typed option like kernelParams needs plain priority precisely
          # so it concatenates with every other module's own contributions,
          # rather than racing them for a tier that usually loses). Nothing
          # else in this module or a typical base profile sets
          # boot.initrd.network.* or boot.initrd.systemd.network.*, so plain
          # `=` is the honest priority here -- see the Restart override further
          # down for the one case in this whole feature where that stops being
          # true and mkForce becomes genuinely necessary.
          boot.initrd.network.enable = true;
          boot.initrd.network.ssh = {
            enable = true;
            port = 22;
            authorizedKeys = ru.authorizedKeys;
          };
          # With systemd-initrd the classic udhcpc path is off; networkd
          # handles the link, but `network.enable` alone declares no
          # `.network` unit, so the NIC would get no lease. DHCP every
          # ethernet link explicitly so the box is reachable for the unlock.
          boot.initrd.systemd.network = {
            enable = true;
            networks."10-uplink" = {
              matchConfig.Name = "en* eth*";
              networkConfig.DHCP = "yes";
            };
          };

          # The NIC drivers the initrd must load to get on the network.
          boot.initrd.availableKernelModules = [
            "virtio_net" # VM testing
            "e1000e"
            "igb"
            "igc"
            "r8169"
            "tg3"
            "atlantic" # common server/desktop NICs
          ]
          # ── TPM2 driver, only when remote unlock needs to talk to a chip ──
          # `remoteUnlock.enable = true` makes sshd's
          # LoadCredentialEncrypted= run `systemd-creds decrypt --tpm2-device=...` INSIDE THE
          # INITRD (see nixboot-seal-hostkey/the sshd credential wiring above) -- which needs the
          # kernel to already be talking to the TPM chip (/dev/tpmrm0) by then. Without the driver
          # in the initrd's own module set, that decrypt simply cannot reach the chip at all,
          # regardless of whether the PCR/passphrase side of things is otherwise correct.
          # A driver module is mechanics, and nixboot is the component that knows the
          # sealed-key path needs it. Additive-only (a list-type option merges), so this
          # can never collide with a host that already lists these some other way.
          ++ lib.optionals ru.enable [
            "tpm_crb"
            "tpm_tis"
          ];

          # ── CROSS-MODULE COUPLING nixboot cannot see, let alone fix ──
          # Everything above only gets an operator AS FAR AS a live sshd
          # session in the initrd. Whether that operator then has time to type
          # the secret at all is decided by disk-layout config this module
          # deliberately does not own (see the header SCOPE note): systemd's
          # own DefaultDeviceTimeoutSec (90s) kills the DEVICE JOB behind a
          # neededForBoot LUKS mount independently of the crypttab password
          # PROMPT's own "wait forever" default -- a slow-POST server plus an
          # unanswered prompt hits this even though initrd-SSH itself is up
          # and reachable the whole time. nixnas's fix lives entirely in its
          # own disk-layout module, one `x-systemd.device-timeout=0` on the
          # crypttab entry and one on the neededForBoot mount's fileSystems
          # options (nixnas/modules/boot/disk.nix:40-79, field-proven incident) -- NOT ported here, because nixboot has no LUKS
          # member list to attach it to. Whoever composes remoteUnlock.enable
          # = true alongside their own initrd LUKS config on THIS flake must
          # carry that same fix themselves, or remote-unlock's entire "wait
          # forever for a human" promise is false past 90 seconds.
        })
        ## ── TPM2-sealed key, delivered as a systemd credential ──
        (lib.mkIf ru.enable {

          # No static key in the initrd. sshd itself loads the TPM2-sealed
          # credential the stub delivered and systemd decrypts it during
          # activation -- the plaintext lands in the unit's
          # $CREDENTIALS_DIRECTORY, which HostKey points at. A missing
          # credential means no SSH identity and therefore no remote prompt.
          # ignoreEmptyHostKeys silences the NixOS empty-hostKeys assertion.
          # No ESP mount of its own here, no vfat/codepage modules, no
          # bespoke unseal unit -- systemd's credential machinery does it all.
          boot.initrd.network.ssh.ignoreEmptyHostKeys = true;
          boot.initrd.network.ssh.extraConfig = ''
            HostKey ${hostKeyCredPath}
          '';

          # sshd inherits the stub-provided credential by name and TPM2-decrypts
          # it (`--with-key=tpm2`, sealed below). Failure semantics
          # (systemd's exec-credential.c) are load-bearing here:
          #   - credential DELIVERED + decrypts        -> boot 2+ normal path,
          #     stable identity.
          #   - credential DELIVERED + decrypt FAILS    -> tampered chain / PCR
          #     mismatch: the unit hard-fails during credential setup, BEFORE
          #     any ExecStartPre -- the box stays locked
          #     (intentional: a stolen stick cannot present a plausible unlock
          #     prompt).
          #   - credential MISSING (genuine first boot)  -> sshd has no host
          #     identity and remote unlock remains unavailable until stage 2
          #     seals one after a console boot.
          #   - credential DELIVERED but NEVER SEALED (systemd's null key) ->
          #     systemd itself may accept it, the second ExecCondition below
          #     does not: no SSH.
          boot.initrd.systemd.services.sshd.serviceConfig.LoadCredentialEncrypted = [ credName ];

          # LoadCredentialEncrypted deliberately treats a genuinely missing credential as empty.
          # Without an explicit condition, first-boot sshd therefore starts with HostKey pointing
          # at a nonexistent file: it cannot authenticate any connection, but it still listens on
          # port 22. Repeated health probes then accumulate OpenSSH per-source penalties against
          # that unusable listener and can obscure the normal stage-2 daemon after console unlock.
          # `%d` is systemd's per-unit credential directory. Credential loading/decryption happens
          # before ExecCondition, so the three security outcomes remain exact:
          #   missing (first boot) -> cleanly skipped, no listener;
          #   present + valid      -> non-empty key, sshd starts;
          #   present + invalid    -> credential setup hard-fails before this condition.
          #
          # "Valid" is not enough. Where the firmware reports no TPM, or Secure Boot is off, systemd also opens a
          # credential that was never sealed. The private key of such a credential can be read by everyone who held
          # the boot medium, and everyone who held it can have put it there: an SSH prompt with that key would hand
          # them the passphrase. So the second condition opens the delivered credential once more and refuses the
          # null key. It writes to /dev/null, never to stdout: that is the journal. sshd has no mount namespace of
          # its own, which would hide @encrypted.
          boot.initrd.systemd.services.sshd.serviceConfig.ExecCondition = [
            "${pkgs.coreutils}/bin/test -s %d/${credName}"
            "${initrdSystemdCreds} --refuse-null --name=${credName} decrypt /run/credentials/@encrypted/${credName} /dev/null"
          ];
          boot.initrd.systemd.storePaths = [ initrdSystemdCreds ];

          # ── BOUND THE FAILED-UNSEAL HAMMER (the DA-lockout defense) ──
          # nixpkgs' initrd-ssh module (nixos/modules/system/boot/initrd-ssh.nix,
          # its `services.sshd.serviceConfig.Restart = "on-failure";`) sets this
          # at PLAIN priority (100), not `lib.mkDefault` -- so, unlike every
          # `boot.loader.*` write elsewhere in this file (which only ever needs
          # to beat a profile's `mkDefault` at 1000), `lib.mkOverride 500` here
          # would LOSE to nixpkgs' own definition and silently do nothing: 500
          # is a higher (weaker) priority number than 100, and NixOS keeps the
          # LOWEST-priority-number definition. This is the one write in this
          # whole file that genuinely needs `lib.mkForce`, verified by reading
          # nixpkgs' own module rather than assumed -- the top-of-file priority
          # discipline note is scoped to `boot.loader.*`, where the competing
          # definitions really are all `mkDefault`; it was never a blanket ban
          # on ever beating a plain-priority nixpkgs default, only on reaching
          # for `mkForce` where `mkOverride 500` already does the job.
          #
          # On the ONE post-Secure-Boot-enrollment boot, the delivered .cred no
          # longer decrypts against the new PCR 7, so credential setup
          # hard-fails -- and with `on-failure` systemd RETRIES the whole
          # activation, each retry firing another TPM2 unseal attempt. Those
          # repeated failed unseals are exactly what drove an fTPM into
          # dictionary-attack lockout (TPM_RC_LOCKOUT) in the field on the
          # source host, which then defeats the stage-2 self-heal too (its own
          # `systemd-creds encrypt` also needs the TPM). Force NO restart
          # instead: a stale cred costs exactly ONE failed unseal, sshd stays
          # down for that single boot (the console prompt, if this host has
          # one, is still there -- Secure Boot enrollment is a
          # physically-present step anyway), and `nixboot-seal-hostkey`
          # RE-SEALS in stage 2 so the NEXT boot's initrd-SSH comes up clean.
          # The intentional anti-downgrade semantics stay unchanged.
          boot.initrd.systemd.services.sshd.serviceConfig.Restart = lib.mkForce "no";

          # ── Stage-2 seal service (SELF-HEALING) ──────────────────────────────
          # Generates the ed25519 key and TPM2-seals it into the ESP's
          # loader/credentials/ dir with `--with-key=tpm2` (TPM2-only key
          # derivation -- the /var credential secret is not available in the
          # initrd) bound to `remoteUnlock.tpm2.pcrs`. Without a TPM that seals
          # it makes no key, leaves a sealed one alone, says that remote unlock
          # is off and succeeds; a key that was never sealed it removes at
          # once. `esp.mountPoint` is
          # already mounted in stage 2 (nixboot never mounts it itself, but a
          # host with remoteUnlock.enable = true necessarily has it up by
          # multi-user.target), so this is a plain file write. From here on the
          # lanzaboote stub auto-delivers it to every initrd.
          #
          # Runs on EVERY boot (`wantedBy = multi-user.target`, no
          # ConditionPathExists gate) and decides idempotency IN THE SCRIPT with
          # a real DECRYPT self-test: if the .cred exists AND still decrypts
          # against the LIVE TPM/PCR state, it does nothing (fingerprint
          # unchanged); if the .cred is MISSING or FAILS to decrypt, it
          # (re)generates + (re)seals. This is what makes the one-time PCR 7
          # change from Secure Boot key enrollment SELF-HEAL on the next boot
          # instead of leaving a permanently-undecryptable .cred -- the field
          # incident this exists to prevent: a pre-enrollment seal plus an
          # existence-only gate left the initrd-SSH host key NEVER re-sealed,
          # bricking remote unlock, while the repeated failed-unseal retries
          # (see the Restart comment above) drove the fTPM into DA lockout on
          # top of it. Correctness: firmware extends PCR 7 before the
          # bootloader and does NOT re-extend it between stage 1 and stage 2, so
          # a stage-2 decrypt success here GUARANTEES the stage-1 initrd-sshd
          # unseal succeeds next boot.
          systemd.services.nixboot-seal-hostkey = {
            description = "nixboot: generate + TPM2-seal the initrd SSH host key credential (self-healing across PCR changes)";
            wantedBy = [ "multi-user.target" ];
            after = [
              "local-fs.target"
              "sysinit.target"
            ];
            serviceConfig = {
              Type = "oneshot";
              RemainAfterExit = true;
              StandardOutput = "journal+console";
              StandardError = "journal+console";
              ExecStart = "${tpmSshCredentialMaintainer}/bin/nixboot-seal-initrd-ssh-credential";
            };
          };

          # nixboot-verify reads the sealed credential back (Check 8, in its
          # script) -- order it after this so it always reads a
          # freshly-(re)sealed .cred rather than racing it. `after` alone is
          # not enough: a switch starts the units it changed one by one, in no
          # fixed order, and systemd holds a start back only for a unit that
          # already has a job. Verify could then read a key that was never
          # sealed just before the seal service removes it, and its FAIL would
          # roll back the very switch that brings the repair. `wants` puts both
          # into one transaction. Not `requires`: a failed seal should still
          # let the rest of verify's checks run, not vanish along with this unit.
          systemd.services.nixboot-verify = lib.mkIf cfg.verify.enable {
            wants = [ "nixboot-seal-hostkey.service" ];
            after = [ "nixboot-seal-hostkey.service" ];
          };
        })
  ]);
}
