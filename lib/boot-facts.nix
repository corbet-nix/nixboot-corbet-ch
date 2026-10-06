# SPDX-License-Identifier: MIT OR Apache-2.0
# lib/boot-facts.nix -- shared derived facts over `config.nixboot`.
#
# A plain function of explicitly passed inputs (never `_module.args`).
# Single source for the predicates and projections every nixboot backend
# file reads: loader family, seal liveness, the sbctl-conf gate, the ESP
# capacity estimate, the defensive nixstorage-layout projection, the
# remote-unlock shorthand, and the credential paths. `nsImages` and
# `sshPackage` arrive as arguments so this file never reaches past its
# own inputs into a composing host's `config`.
{
  lib,
  cfg,
  nsImages,
  sshPackage,
}:
let
  # Every knob this module wires straight into `boot.loader.systemd-boot.*` -- editor, graceful,
  # consoleMode, configurationLimit -- is a systemd-boot MENU concept that lanzaboote's own stub
  # also reads from the same namespace (it builds on the systemd-boot stub, it does not replace
  # its options). limine has its OWN, differently-shaped option tree
  # (`boot.loader.limine.enableEditor`/`.maxGenerations`, no `graceful` or `consoleMode`
  # equivalent at all) and must never fall through to writing `systemd-boot.*` silently --
  # every write and assertion below that is specific to the systemd-boot/lanzaboote pair gates on
  # this, so adding a FOURTH loader later only ever means adding a fourth branch, never widening
  # this one by accident.
  isSystemdBootFamily = cfg.loader.program == "systemd-boot" || cfg.loader.program == "lanzaboote";
  isLimine = cfg.loader.program == "limine";
  # Does THIS host actually get an /etc/sbctl/sbctl.conf out of nixboot? Bound once because
  # three separate things must agree on the answer -- the write itself, the "config file for
  # an absent tool" warning, and nixboot-verify's key-material check -- and each of the three
  # conditions is easy to forget in one place while remembering it in the others:
  #   sbctlCompat      -- the operator asked for it (default TRUE),
  #   keySource        -- lanzaboote's own module writes this identical /etc path on
  #                       autogenerate hosts, and two definitions of one file is a build
  #                       failure, not a merge (see the write's own comment),
  #   pkiBundle        -- there is somewhere real to point at. The first two are BOTH
  #                       satisfied by their own defaults, so without this the file got
  #                       written on every host that merely enabled nixboot, naming the
  #                       literal path "null/keys".
  sbctlConfWritten =
    cfg.secureBoot.sbctlCompat
    && cfg.secureBoot.keySource != "autogenerate"
    && cfg.secureBoot.pkiBundle != null;
  # ── nixstorage.layout: read defensively, see the ESP option block for why ──
  # Which layout image describes THIS host's medium cannot be guessed, so it is named by
  # esp.fromLayout. Absent that (or absent nixstorage entirely) every derived default
  # falls back to null and the operator states the facts directly.
  espSourceImage =
    if cfg.esp.fromLayout != null && nsImages ? "${cfg.esp.fromLayout}" then
      nsImages."${cfg.esp.fromLayout}"
    else
      null;
  espSourcePart =
    if espSourceImage == null then
      null
    else
      lib.findFirst (p: p.role or null == "esp") null (espSourceImage.partitions or [ ]);
  # This is deliberately only the generic, opt-in-off warning estimate. A
  # Lanzaboote generation carries an initrd as well as its small signed stub,
  # so a flat "one MiB per generation" estimate is dangerously false. Hosts
  # that turn on generations.capacity get a real declared budget and runtime
  # pre-install collector from lanzaboote-retention.nix instead.
  espProjectedMiB = cfg.generations.keep * 64 + 64;
  ## ── Remote unlock (initrd SSH) plumbing ─────────────────────────────────
  ## `ru` short-hands `cfg.remoteUnlock` the same way `cfg` short-hands
  ## `config.nixboot` above -- both are read lazily, so binding them here
  ## ahead of the options section they describe is the same pattern
  ## `espProjectedMiB` already uses for `cfg.generations.keep`.
  ru = cfg.remoteUnlock;

  # Remote unlock has one identity path: a TPM2-sealed systemd credential.
  # A device class without a usable TPM leaves remoteUnlock disabled and uses
  # its local/IPMI console.
  sealActive = ru.enable;
  # `sshPackage` (the same openssh whose sshd the nixpkgs initrd-ssh module
  # copies in -- reusing it for ssh-keygen adds almost nothing to the initrd
  # closure; also used by nixboot-verify on the stage-2 system, where it is
  # already a normal store path) arrives as an argument: each composing module
  # reads `config.programs.ssh.package` itself and passes it here.

  # The host key travels as a TPM2-sealed *systemd credential*. This name is
  # shared across three touch-points: the sealed file `<credName>.cred`, the
  # `--name=` baked into the ciphertext, and sshd's `LoadCredentialEncrypted=`
  # that inherits + decrypts it.
  credName = "nixboot-initrd-hostkey";
  # The ESP's global credential drop-in dir, relative to THIS module's own
  # `esp.mountPoint` -- deliberately not a hardcoded `/boot` the way nixnas's
  # source is, since nixboot already owns esp.mountPoint as a declared fact
  # and a host that mounts its ESP somewhere else must not get a silently
  # wrong credential path. lanzaboote's stub is what scans
  # `\loader\credentials\*.cred` and packs it into the initrd on every boot
  # after the first seal.
  credEspPath = "${cfg.esp.mountPoint}/loader/credentials/${credName}.cred";
  # Where systemd hands the DECRYPTED credential to the sshd unit ($CREDENTIALS_DIRECTORY).
  hostKeyCredPath = "/run/credentials/sshd.service/${credName}";
  # The seal service drops the PUBLIC half beside the .cred for out-of-band verification
  # (and for nixboot-verify's Check 7, below).
  pubEspPath = "${lib.removeSuffix ".cred" credEspPath}.pub";
in
{
  inherit
    isSystemdBootFamily
    isLimine
    sbctlConfWritten
    espSourceImage
    espSourcePart
    espProjectedMiB
    ru
    sealActive
    credName
    credEspPath
    hostKeyCredPath
    pubEspPath
    sshPackage
    ;
}
