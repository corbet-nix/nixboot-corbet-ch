# nixboot

**One declarative boot stance per host: the loader that owns the ESP, its menu
policy, generation retention, Secure Boot posture, extra UKIs, and a post-boot
readback that checks the live system actually matches the declaration.**

## What it does

nixboot is a NixOS module that owns the mechanisms between firmware and
`switch-root`: which program installs to the ESP (`systemd-boot`, `lanzaboote`,
`limine`, or `none`), the loader menu knobs that carry across those programs,
the declared shape of an ESP that already exists, how many generations stay in
the rollback menu, whether a fresh generation gets a bounded number of boot
attempts before fallback, the Secure Boot posture and its operator-run
enrollment command, optional secondary UKIs, and a `nixboot-verify` service
that reads each managed knob back from the running system.

It never partitions, formats, or mounts storage; it declares and verifies facts
about an ESP that another owner created. Kernel selection, disk-layout identity,
and LUKS/ZFS unlock members stay with their own modules. The one deliberate
exception is `media.usb.enable`, which is wired independently of
`nixboot.enable` so a host that owns its own boot chain can reuse only the initrd
USB modules.

A second, narrower backend targets Arch-family hosts managed by
[system-manager](https://github.com/numtide/system-manager). It declares native
packages, builds Unified Kernel Images from the installed kernel's `pkgbase`,
and stages systemd-boot without touching the current firmware entry until an
operator runs the separate cutover. It does not own a NixOS kernel closure.

## Flake outputs

| Output | Contents |
|---|---|
| `nixosModules.default`, `nixosModules.nixboot` | The NixOS module: `modules/nixboot.nix`, `modules/extra-entries.nix`, `modules/image-artifact.nix`, `modules/lanzaboote-retention.nix`. |
| `systemManagerModules.default`, `systemManagerModules.nixboot` | The system-manager backend: `modules/system-manager-systemd-boot.nix`. |
| `lib.mkUki`, `lib.mkUkiSigningRequest`, `lib.mkUkiSigner`, `lib.mkSignedUkiVerifier` | Two-phase UKI signing helpers: build, request, sign, verify. |
| `lib.mkPkiArchiveTools`, `lib.mkTpmSshCredential` | Interactive PKI archive tools and the shared TPM-sealed initrd SSH credential maintainer. |
| `lib.mkSystemdBootArtifact`, `lib.mkEfiDiskImageVerifier`, `lib.mkEfiDiskImageCheck` | Offline systemd-boot artifact and raw-disk acceptance helpers. |
| `packages.x86_64-linux.pki-archive-tools` | The packaged PKI archive tools. |
| `checks.x86_64-linux.*` | Evaluation, build, image, signing, and VM checks; see [Checks](#checks). |
| `formatter.x86_64-linux` | `nixfmt-rfc-style`. |

The only flake input is `nixpkgs`, used by `checks` and `packages`. The modules
take `pkgs` from the consuming evaluation.

## Options

All paths below are NixOS options under `nixboot.*` unless marked otherwise.
Types and defaults are taken from the declaring module.

### Core

| Option | Type | Default | Purpose |
|---|---|---|---|
| `nixboot.enable` | bool | `false` | Enable nixboot's NixOS boot stance. |
| `nixboot.media.usb.enable` | bool | `false` | Add `usb_storage`, `uas`, `xhci_pci`, and `ehci_pci` to `boot.initrd.availableKernelModules`; independent of `nixboot.enable`. |

### `nixboot.loader.*`

Declared in `modules/nixboot-loader.nix`.

| Option | Type | Default | Purpose |
|---|---|---|---|
| `loader.program` | enum `systemd-boot`, `lanzaboote`, `limine`, `none` | required, no default | Which program owns the ESP. |
| `loader.timeout` | nullOr unsigned integer | `null` | Seconds the menu waits before booting the default entry; `null` leaves it unmanaged. |
| `loader.editor` | bool | `false` | Whether the kernel command line can be edited from the boot menu. |
| `loader.consoleMode` | nullOr enum `"0"`, `"1"`, `"2"`, `"auto"`, `"max"`, `"keep"` | `null` | UEFI menu resolution; systemd-boot/lanzaboote only. |
| `loader.efiVariables` | enum `write`, `removable` | required, no default | Whether firmware gets an NVRAM entry or the removable-media fallback path is used. |
| `loader.graceful` | bool | `false` | Treat a bootloader-install failure during switch as a warning; systemd-boot/lanzaboote only. |
| `loader.selfHeal` | bool | `false` | Install a oneshot that re-runs `bootctl install` every boot; systemd-boot/lanzaboote only. |
| `loader.biosDevice` | nullOr str | `null` | Whole disk that receives limine's BIOS stage, for a hybrid BIOS+UEFI disk; limine only. |
| `loader.biosPartitionIndex` | nullOr positive integer | `null` | 1-based GPT index of the BIOS boot partition on `biosDevice`; limine only. |
| `loader.fileChecksums` | nullOr enum `off`, `warn`, `enforce` | `null` | limine BLAKE2b file-checksum policy; limine only. |

### `nixboot.console.*`

| Option | Type | Default | Purpose |
|---|---|---|---|
| `console.primary` | nullOr enum `video`, `serial` | `null` | Which console is last on the kernel command line and therefore `/dev/console`; `null` leaves `console=` entries unmanaged. |
| `console.serialDevice` | str | `"ttyS0"` | Serial tty used when `console.primary` is managed. |
| `console.serialBaud` | positive integer | `115200` | Baud rate for `console.serialDevice`. |

### `nixboot.esp.*`

Declared in `modules/nixboot-esp.nix`. These are assertion and verification
facts; nixboot never mounts or creates the ESP.

| Option | Type | Default | Purpose |
|---|---|---|---|
| `esp.mountPoint` | str | `"/boot"` | Where the ESP is mounted. |
| `esp.fromLayout` | nullOr str | `null` | Name of a `nixstorage.layout.images.<name>` whose `esp`-role partition supplies the defaults below. |
| `esp.byLabel` | nullOr str | the layout's ESP `espLabel`, else `null` | FAT label the filesystem at `esp.mountPoint` must carry. |
| `esp.capacityMiB` | nullOr positive integer | the layout's ESP `sizeMiB`, else `null` | Declared ESP size, used for headroom warnings. |
| `esp.foreignPaths` | listOf str | `[]` | Paths on the ESP that belong to another owner and must never be touched or collected. |

### `nixboot.generations.*`

| Option | Type | Default | Purpose |
|---|---|---|---|
| `generations.keep` | positive integer | `8` | Number of normal systems kept bootable. |
| `generations.capacity.enable` | bool | `false` | Use the capacity-accounted Lanzaboote retention path. |
| `generations.capacity.generationMiB` | positive integer | `64` | Worst-case ESP budget per retained normal generation. |
| `generations.capacity.reserveMiB` | positive integer | `64` | Free ESP space that must remain after pre-install collection. |
| `generations.capacity.fixedMiB` | positive integer | `32` | ESP budget for the primary loader, credentials, and fixed metadata. |
| `generations.capacity.extraReservedMiB` | unsigned integer | `0` | Additional budget for protected UKIs maintained outside `extraEntries`. |
| `generations.capacity.lanzabootePackage` | nullOr package | `null` | Exact upstream `lzbt` package; required when capacity retention is enabled. |

### `nixboot.trial.*`

The way back from a new system that does not come up, on NixOS with systemd-boot or Limine and the systemd initrd
(`nixosModules.trial`, also part of the default module; it does not need `nixboot.enable`).

With systemd-boot every new system gets one boot. It is kept only when `healthCheck` passes after multi-user.target;
otherwise a timer (one in the initrd, one in the system) restarts the machine and the loader takes the last system that
booted successfully. A kernel panic restarts by itself. Only that system and the newest one stay bootable, and no
default entry stays stored in the firmware. The proven system's entry carries no counter, also when the loader writes it
anew, so one bad start cannot lose the way back. While the loader is written that entry has a copy (`proven.conf`), and
a specialisation is sorted behind every main entry, so a spare of the failed system is not tried before the proven one.
A frozen kernel is out of reach: it needs a reset from outside.

Limine counts no boots. There a system is on trial when `nixboot-kexec [SYSTEM]` started it (default: what the system
profile names); an ordinary switch or restart is no trial. The command starts SYSTEM by kexec, with its initrd secrets,
and leaves the boot partition alone, so every restart and every power cycle gives the old system. The same health check
and deadlines apply. Only after the check has passed is the system written to the boot partition and read back there
(as `verify.limine` does). Until then `switch-to-configuration switch` and `boot` are refused. If the installation fails,
the old system is written again (`not installed`), and the machine stays up with the new one until its next restart.

`nixboot-kexec` refuses with status 3 and a reason on stderr, and nothing has changed: also when the way back is not
whole, or is a system without `nixboot.trial`: the first system that has it is installed by an ordinary switch.
`nixboot-kexec --check [SYSTEM]` asks the same questions, loads the kernel and unloads it again: status 0 or 3, no restart
and no record.

Other programs may read the outcome in `/var/lib/nixboot/trial.json`; the path and these words stay. `system` is the
system that was started, `previous` the one before it, `result` one of `running`, `good`, `fell back` and
`not installed`, `why` the reason (from the journal, which has to be persistent for that). No file: never tried.

- A start that hangs before its initrd without a kernel panic still needs a power cycle.
- A power cut while the boot partition is written gives the old or the new system, except in the moment in which the
  loader itself is replaced: with a new version of Limine, and with UEFI and `loader.fileChecksums = "enforce"` always.
- The health check is part of the start: it must not wait for the start to end (`systemctl is-system-running --wait`).
- Switch on `restartDeadline` too: it ends a way down that hangs, before the kexec and at the deadline.

| Option | Default | Meaning |
|---|---|---|
| `trial.enable` | `false` | Switch the above on. |
| `trial.healthCheck` | `[ ]` (refused) | Command whose exit status 0 confirms a freshly booted system. |
| `trial.healthRetrySeconds` | `30` | The health check is asked again after this pause, until it passes or the deadline ends it. |
| `trial.initrdDeadline` | `"10min"` | A system on trial still in the initrd then is restarted. |
| `trial.systemDeadline` | `"20min"` | A system on trial not confirmed then is restarted. |
| `trial.panicSeconds` | `30` | The kernel's `panic=`. |
| `trial.watchdogSeconds` | `60` | `RuntimeWatchdogSec` (initrd too), for machines with a hardware watchdog; the machine's own value wins, `null` leaves it out. |

With systemd-boot the machine's garbage collection must not delete system generations on its own (`--delete-older-than`
and `--delete-generations` would remove the proven one). If generations are kept from a build-time limit, leave room for
four: two publications inside one trial leave the proven system, the booted one on trial, the current and the incoming
one. With fewer the loader leaves out the proven system, which has the lowest number.

### `nixboot.shutdown.keepSwap`

Swap stays on while the machine goes down (`nixosModules.shutdownSwap`, also part of the default module; it does not
need `nixboot.enable`; default `false`). systemd stops every swap beside the services, and swapoff then reads all of it
back while programs that own it may still run: minutes, or a timeout. With the option, only systemd's last program
switches swap off, after every process has ended. It applies to every swap unit and keeps the mapping of a randomly
encrypted swap open. Nothing is stopped or restarted when it is switched on. A swap file on a file system that is
unmounted at shutdown is still switched off with that file system.

### `nixboot.restartDeadline.*`

A restart always ends (`nixosModules.restartDeadline`, also part of the default module; it does not need
`nixboot.enable`). Units get `stopSeconds` to stop. One process starts with the restart, survives systemd's last kill
rounds and resets the machine through SysRq if it still runs after `resetSeconds`: a unit that does not stop, a last
stage that stands still, a driver that hangs on the way down. It holds nothing on a disk, so it is not what keeps a file
system from being unmounted. It has to be active in the system that is being left. Out of reach: a kernel that hangs
with interrupts off, and a kexec or firmware that hangs after the restart call. The restart by which the deadlines of
`nixboot.trial` leave a failed system is covered too.

| Option | Default | Meaning |
|---|---|---|
| `restartDeadline.enable` | `false` | Switch the above on. |
| `restartDeadline.stopSeconds` | `300` | Job timeout of reboot.target and kexec.target. |
| `restartDeadline.resetSeconds` | `600` | Forced reset this long after the restart began; at least `stopSeconds` + 270. |

### `nixboot.bootCounting.*`

| Option | Type | Default | Purpose |
|---|---|---|---|
| `bootCounting.tries` | nullOr positive integer | `null` | Boots a fresh generation gets before the loader falls back; systemd-boot and lanzaboote only. |

### `nixboot.secureBoot.*`

| Option | Type | Default | Purpose |
|---|---|---|---|
| `secureBoot.enable` | bool | `false` | Sign boot images with operator-owned keys and verify them in firmware. |
| `secureBoot.pkiBundle` | nullOr str | `null` | Path to the sbctl PKI (PK/KEK/db key and certificate tree). |
| `secureBoot.keySource` | enum `stable`, `autogenerate` | `"stable"` | Whether keys are supplied durably or minted on first boot. |
| `secureBoot.opromPolicy` | enum `tpm-eventlog`, `microsoft`, `none` | `"tpm-eventlog"` | Option-ROM allowance passed to `sbctl enroll-keys`. |
| `secureBoot.enrollTool.enable` | bool | `true` | Install the manual `nixboot-enroll-sb` enrollment command. |
| `secureBoot.sbctlCompat` | bool | `true` | Write `/etc/sbctl/sbctl.conf` pointing at `secureBoot.pkiBundle`. |

### `nixboot.tools.*`

Declared in `modules/tool-options.nix` and imported by both backends.

| Option | Type | Default | Purpose |
|---|---|---|---|
| `tools.sbctl.enable` | bool | `secureBoot.enable` | Put the `sbctl` CLI on PATH. |
| `tools.sbsigntool.enable` | bool | `secureBoot.enable` | Put `sbsign`/`sbverify` on PATH. |
| `tools.efitools.enable` | bool | `false` | Put `efitools` (`efi-readvar`) on PATH for NVRAM inspection and backup. |
| `tools.hwdetect.enable` | bool | `false` | Put `hwdetect` on PATH; selected by the system-manager backend, which is the only backend with the package. |

### `nixboot.firmware.*`

Declared in `modules/firmware-tools.nix` and imported by both backends.

| Option | Type | Default | Purpose |
|---|---|---|---|
| `firmware.fwupd.enable` | bool | `false` | Select `fwupd` for UEFI capsule updates. |
| `firmware.dmidecode.enable` | bool | `false` | Select `dmidecode` for local SMBIOS inventory. |
| `firmware.packageNames` | listOf str, read-only | derived from the two enables | Selected native package names. |

### `nixboot.extraEntries.<name>.*`

Declared in `modules/extra-entries.nix` as `attrsOf submodule`; default `{}`.
Each attribute is one maintained, non-default UKI.

| Option | Type | Default | Purpose |
|---|---|---|---|
| `<name>.toplevel` | package | required, no default | `system.build.toplevel`-shaped derivation the entry boots. |
| `<name>.espFileName` | str | required, no default | Name under `EFI/Linux/`; must end in `.efi` and must not start with `nixos-`. |
| `<name>.sign.enable` | bool | `false` | Sign the UKI with `sbsign` before placing it. |
| `<name>.sign.pkiBundle` | nullOr str | `secureBoot.pkiBundle` | PKI bundle whose db key signs this entry. |
| `<name>.history.keep` | positive integer | `1` | Number of UKIs retained, including the current one. |
| `<name>.espCapacityMiB` | nullOr positive integer | `null` | Worst-case ESP budget per retained UKI; required when capacity retention is enabled. |
| `<name>.bootEntry.enable` | bool | `false` | Also register a firmware NVRAM boot entry for this UKI. |
| `<name>.bootEntry.label` | str | the attribute name | Firmware NVRAM label for that entry. |

### `nixboot.verify.*`

| Option | Type | Default | Purpose |
|---|---|---|---|
| `verify.enable` | bool | `true` | Run `nixboot-verify` after boot and log PASS/FAIL/SKIP per managed knob. |
| `verify.limine` | bool | `false` | Read limine's menu back after every installation, which fails if it is not right, and in `nixboot-verify`: the first entry is the installed system, every file it names is there and whole, its initrd secrets are today's. By hand: `nixboot-verify-limine [SYSTEM]`. Not read: the loader's own files. With `loader.biosDevice` the installation also fails when the boot sectors cannot be written, which nixpkgs' installer ignores. |

### `nixboot.imageArtifact.*`

Declared in `modules/image-artifact.nix`; produces
`system.build.nixbootBootArtifact` and
`system.build.nixbootBootArtifactManifest`.

| Option | Type | Default | Purpose |
|---|---|---|---|
| `imageArtifact.enable` | bool | `false` | Produce the checked offline UEFI/systemd-boot artifact. |
| `imageArtifact.deviceClass` | enum `nixarch`, `nixnas`, `nixvps` | required, no default | Generic device class carried by the artifact. |
| `imageArtifact.name` | str matching `^[A-Za-z0-9][A-Za-z0-9._-]*$` | `"${deviceClass}-${role}"` | Stable public artifact name. |
| `imageArtifact.role` | enum `primary`, `nixrescue` | `"primary"` | Boot role of the artifact. |
| `imageArtifact.title` | str | `config.system.nixos.distroName` | systemd-boot entry title. |
| `imageArtifact.version` | str | `"Generation 1 <distroName> <label> (Linux <version>)"` | Version shown by systemd-boot. |
| `imageArtifact.entryId` | str matching `^[A-Za-z0-9][A-Za-z0-9._-]*$` | `"nixos-generation-1"` or `"nixrescue-generation-1"` | Type-1 BLS entry basename. |
| `imageArtifact.sortKey` | str matching `^[A-Za-z0-9][A-Za-z0-9._-]*$` | `"nixos"` or `"nixrescue"` | systemd-boot sort key for the initial entry. |

Enabling the artifact asserts `nixboot.enable`, `loader.program = "systemd-boot"`,
and `loader.selfHeal = true` (the module defaults the latter to `true`).

### `nixboot.imageArtifact.disk.*`

Declared in `modules/image-disk.nix`; requires `imageArtifact.enable`.

| Option | Type | Default | Purpose |
|---|---|---|---|
| `disk.enable` | bool | `false` | Bake a complete systemd-repart disk image. |
| `disk.imageName` | str | `config.networking.hostName` | Base filename of the output image. |
| `disk.format` | enum `raw`, `raw.zst` | `"raw"` | Output image format. |
| `disk.compressionAlgorithm` | enum `zstd`, `xz`, `zstd-seekable` | `"zstd"` | Compression used when `format = "raw.zst"`. |
| `disk.sectorSize` | positive integer | `512` | Sector size of the disk image in bytes. |
| `disk.imageSize` | nullOr strMatching | `null` | Total image size (a byte count with an optional K/M/G/T/P suffix, or `auto`); `null` leaves `image.repart.imageSize` at its own default. |
| `disk.espSize` | str | `"512M"` | Fixed ESP partition size. |
| `disk.rootSize` | str | `"2G"` | Minimum root partition size at bake time. |

### system-manager backend: `nixboot.systemdBoot.*`

Declared in `modules/system-manager-systemd-boot.nix`,
`modules/system-manager-loader.nix`, and `modules/system-manager-cutover.nix`.
The same `nixboot.tools.*` and `nixboot.firmware.*` options above are also
available on this plane.

| Option | Type | Default | Purpose |
|---|---|---|---|
| `systemdBoot.enable` | bool | `false` | Enable the staged native systemd-boot and UKI backend. |
| `systemdBoot.esp.mountPoint` | str | `"/boot"` | Mounted FAT ESP; never created or mounted here. |
| `systemdBoot.firmwarePackage` | str | `"linux-firmware"` | Native firmware package kept with the kernel set. |
| `systemdBoot.archPackages` | listOf str, read-only | derived | Native packages selected for a host-provided Arch reconciler. |
| `systemdBoot.bootedKernel.hookText` | str, read-only | generated | Text of the generated pacman hook, exposed for checks. |
| `systemdBoot.kernels` | listOf submodule | `[]` | Native kernels staged as UKIs. |
| `systemdBoot.kernels.*.package` | str | required, no default | Native pacman kernel package. |
| `systemdBoot.kernels.*.packageBase` | str | required, no default | Expected `pkgbase` content for this kernel. |
| `systemdBoot.kernels.*.headersPackage` | nullOr str | `null` | Native headers package for external modules. |
| `systemdBoot.kernels.*.id` | str matching `[a-z0-9-]+` | required, no default | Stable UKI filename suffix. |
| `systemdBoot.kernels.*.fallback` | bool | `true` | Also build a fallback UKI without `autodetect`. |
| `systemdBoot.kernelCmdline` | nullOr lines | `null` | Exact command line embedded in every staged UKI. |
| `systemdBoot.plymouth.enable` | bool | `false` | Select the `plymouth` package; does not add `splash` or the mkinitcpio hook. |
| `systemdBoot.uki.prefix` | str matching `[a-z0-9-]+` | `"nixboot"` | Filename prefix owned by NixBoot under `EFI/Linux`. |
| `systemdBoot.loader.default` | str | `"@saved"` | Default loader entry. |
| `systemdBoot.loader.timeout` | unsigned integer | `3` | Loader menu timeout. |
| `systemdBoot.loader.editor` | bool | `false` | Whether the loader menu allows editing. |
| `systemdBoot.secureBoot.enable` | bool | `false` | Sign staged UKIs with a host-provisioned sbctl key. |
| `systemdBoot.secureBoot.sbctlConfig` | nullOr str | `null` | Root-owned runtime sbctl configuration path. |
| `systemdBoot.bootedKernel.verify.enable` | bool | `true` | Run `nixboot-booted-kernel-verify` after boot and after kernel transactions. |
| `systemdBoot.stage.enable` | bool | `false` | Render the manual stage and verify units. |
| `systemdBoot.cutover.enable` | bool | `false` | Render the manual final cutover unit. |
| `systemdBoot.cutover.efiBootOptionDescription` | str | `"NixBoot systemd-boot"` | Firmware boot-option description used at cutover. |
| `systemdBoot.retireLimine.enable` | bool | `false` | Render the manual Limine-retirement unit. |
| `systemdBoot.retireLimine.packages` | listOf str | `[ "limine" "limine-mkinitcpio-hook" ]` | Native packages removed after a proven cutover. |
| `systemdBoot.retireLimine.legacyArtifacts` | listOf str | `[]` | Exact legacy Limine files to remove. |
| `systemdBoot.retireLimine.legacyEmptyDirectories` | listOf str | `[]` | Legacy directories removed only when empty. |
| `systemdBoot.retireLimine.protectedPaths` | listOf str | `[]` | Non-NixBoot EFI paths whose SHA-256 file set must stay unchanged. |

## Usage

### NixOS

```nix
{
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  inputs.nixboot.url = "git+https://git.corbet.ch/corbet-nix/nixboot-corbet-ch.git?allRefs=1";

  outputs = { self, nixpkgs, nixboot, ... }: {
    nixosConfigurations.host-a = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        nixboot.nixosModules.default
        {
          nixboot = {
            enable = true;
            loader.program = "systemd-boot";
            loader.efiVariables = "write";
            loader.timeout = 5;

            esp = {
              mountPoint = "/boot";
              byLabel = "ESP";
              capacityMiB = 1024;
            };

            generations.keep = 4;
            verify.enable = true;
          };
        }
      ];
    };
  };
}
```

A host that selects `loader.program = "lanzaboote"` must also add the separate
lanzaboote flake's module; nixboot does not import it and has no input for it.
nixboot writes `boot.lanzaboote.*` only when the consuming evaluation declares
those options, and an assertion names the missing module otherwise.

```nix
{
  inputs.nixboot.url = "git+https://git.corbet.ch/corbet-nix/nixboot-corbet-ch.git?allRefs=1";
  inputs.lanzaboote.url = "github:nix-community/lanzaboote";
  inputs.lanzaboote.inputs.nixpkgs.follows = "nixpkgs";

  outputs = { self, nixpkgs, nixboot, lanzaboote, ... }:
    let system = "x86_64-linux"; in {
      nixosConfigurations.host-a = nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [
          nixboot.nixosModules.default
          lanzaboote.nixosModules.lanzaboote
          {
            nixboot = {
              enable = true;
              loader.program = "lanzaboote";
              loader.efiVariables = "write";

              secureBoot = {
                enable = true;
                pkiBundle = "/var/lib/sbctl";
                keySource = "stable";
              };

              generations = {
                keep = 4;
                capacity = {
                  enable = true;
                  lanzabootePackage = lanzaboote.packages.${system}.lzbt;
                };
              };
            };
          }
        ];
      };
    };
}
```

`systemd-boot`, `limine`, and `none` hosts need neither the lanzaboote input nor
its module. A host that keeps `nixboot.enable = false` can still set
`nixboot.media.usb.enable = true` to add only the initrd USB modules.

### system-manager

```nix
{
  imports = [ inputs.nixboot.systemManagerModules.default ];

  nixboot.systemdBoot = {
    enable = true;
    kernels = [
      {
        package = "linux";
        packageBase = "linux";
        headersPackage = "linux-headers";
        id = "main";
      }
    ];
    kernelCmdline = "root=/dev/mapper/root rw";
    stage.enable = true; # renders manual units; does not change firmware state
  };
}
```

The backend asserts that `config.nixcpu.packages.bootMicrocode.archPackage` is
non-null, so the host must also compose a NixCPU declaration that selects early
microcode. It reads that value; it does not install the microcode package
itself.

## Integration with sibling nix* repos

- **Flake inputs.** The only input is `nixpkgs`. No family repo is a flake
  input.
- **Optional external module.** `lanzaboote` is composed by the consumer, never
  by nixboot, and only for `loader.program = "lanzaboote"`. `limine` ships in
  nixpkgs and needs no composition.
- **Defensive option reads.** The NixOS ESP defaults read
  `config.nixstorage.layout.images` only when `esp.fromLayout` names an image;
  the system-manager backend reads `config.nixcpu.packages.bootMicrocode.archPackage`.
  Neither repo is imported, so both reads are inert when those modules are
  absent.
- **Consumers.** `nixnas`, `nixrescue`, and `nixvps` list this repository as a
  flake input. nixboot supplies the boot artifact; it does not own recovery
  content, host composition, or delivery scheduling.

## Checks

All tests have their names under `legacyPackages.x86_64-linux`. Those named `*-vm`, except `tpm-ssh-credential-vm`, run
on demand only: they start virtual machines, so they are not in `checks`, and neither `nix flake check` nor a CI job
runs them. The CI job of `.ci/ccid.toml` evaluates each one, without building it, and a CI run names them as `NOT run`.
Start one by hand, on a machine with `/dev/kvm`, after a change of what it tests.

Each attribute under `checks.x86_64-linux` verifies one of the following.

| Check | What it verifies |
|---|---|
| `eval-tests` | Runs the NixOS eval suite in `checks/check-*.nix` through `checks/default.nix`; fails if any expected assertion, warning, default, rendered unit, or script fragment is absent. |
| `image-artifact-nixos-system` | Builds `system.build.nixbootBootArtifact` from a real evaluated NixOS kernel, initrd, and toplevel. |
| `register-boot-entry-idempotency` | Runs the NVRAM registrar against a fake ESP and proves create, no-op, and stale-entry replacement. |
| `extra-entry-maintainer-builds` | Builds every `extraEntries` maintainer; `writeShellApplication` runs shellcheck at build time. |
| `lanzaboote-retention-installs` | Runs the capacity-retention wrapper against stubbed `bootctl`/`findmnt`/`lsblk`, a scratch ESP, and scratch profiles; proves the booted entry is retained. |
| `lanzaboote-retention-refuses` | Same harness; proves refusal on an ambiguous or mismatched ESP and on a missing write reserve. |
| `system-manager-eval-tests` | Runs the system-manager eval suite in `checks/check-system-manager-*.nix`. |
| `image-artifact-contract` | Library-level artifact checks: manifest schema, device class, role, handoff, loader paths, payload fields, and rejection of an invalid `init`, device class, or materializer. |
| `efi-disk-image`, `efi-disk-image-ext4` | Builds raw disk images and runs the verifier: GPT partition types, filesystems, sector size, and byte-exact ESP contents. |
| `efi-disk-image-refusals` | Accepts transport compression, then proves refusal of a materializer with no output, a partition under the wrong GPT type, and a changed ESP byte. |
| `image-disk` | Builds a systemd-repart image from the real NixOS system and checks partitions, ESP contents, Nix store state, and the store-registration unit. |
| `pki-archive-tools` | Contract test for the PKI encrypt, decrypt, and sign tools. |
| `tpm-ssh-credential-maintainer` | The shared TPM-sealed initrd SSH credential maintainer package. |
| `ssh-credential-states` | Runs the maintainer, `nixboot-verify`'s Check 8 and the initrd sshd's conditions with the real `systemd-creds` and a software TPM process: without a usable TPM nothing is stored and a sealed key stays; a key that was never sealed is refused by the initrd and removed; a TPM that comes back unchanged keeps the fingerprint. |
| `tpm-ssh-credential-vm` | QEMU VM with a virtual TPM: seals an identity, proves an unchanged PCR keeps it, proves a PCR change invalidates it, and proves one reseal restores it. |
| `two-phase-uki-signing` | Builds a UKI, produces a signing request, signs and verifies it with a synthetic PKI, and rejects a wrong db certificate or bytes changed after signing. |
| `boot-trial-vm` | QEMU with OVMF and systemd-boot: a new system that hangs, panics, has no key, is unhealthy or loses power falls back to the proven one; a healthy one stays. |
| `boot-trial-kexec-vm` | The same with Limine under SeaBIOS and `nixboot-kexec`, with a LUKS key in the initrd secrets; power cuts while the boot partition is written; `verify.limine` against a cut file, a wrong entry and an old key. |
| `limine-read-back` | `nixboot-verify-limine` without a VM, against both menu layouts of nixpkgs' installer: every cut or missing file, wrong entry and changed key is refused. |
| `restart-deadline-vm` | A clean restart is not cut short; one that hangs in a unit, a mount or systemd's last program ends in a reset. |
| `shutdown-swap-vm` | A restart with memory swapped out, with and without `shutdown.keepSwap`. |
| `secure-boot-uki-vm` | QEMU with OVMF and an enrolled custom key boots a signed UKI under firmware-enforced Secure Boot and confirms the embedded `init=` reached the command line. |

How they are run:

```sh
# native checks, the default per-push selection
nix flake check

# one check on its own
nix build .#checks.x86_64-linux.eval-tests

# one test on demand; which there are: nix eval --json .#lib.checkSets.on-demand
nix build -L .#boot-trial-vm

# multi-architecture evaluation and all system checks (heavy)
nix flake check --all-systems --keep-going --print-build-logs
```

CI selects checks through `.ci/ccid.toml`: the `verify` job runs the `native` and
`list` selectors, and the manual `heavy` job runs `all-systems`. The adapters
under `.forgejo/workflows/` invoke the shared pinned runner; `flake-check.yml`
runs `nix flake check --all-systems --keep-going --print-build-logs`.

## Repository layout

| Path | Purpose |
|---|---|
| `flake.nix` | Flake entry point: modules, `lib`, `packages`, `checks`, all tests by name (`legacyPackages`), `formatter`. |
| `modules/nixboot.nix` | NixOS entry module; imports the other option modules and holds the shared assertions and warnings. |
| `modules/nixboot-loader.nix`, `modules/nixboot-esp.nix`, `modules/nixboot-secure.nix`, `modules/nixboot-remote.nix`, `modules/nixboot-verify.nix` | NixOS option groups for loader, ESP/generations, Secure Boot/tools, remote unlock, and verification. |
| `modules/extra-entries.nix` | `nixboot.extraEntries.*`: secondary UKIs, history, and optional NVRAM registration. |
| `modules/image-artifact.nix`, `modules/image-disk.nix`, `modules/image-store-registration.nix` | Checked offline artifact and complete systemd-repart disk. |
| `modules/lanzaboote-retention.nix` | Capacity-accounted `lzbt` wrapper. |
| `modules/trial.nix`, `modules/trial-kexec.nix`, `modules/restart-deadline.nix`, `modules/shutdown-swap.nix` | The way back from a new system that does not come up, a restart that always ends, swap during shutdown. |
| `modules/firmware-tools.nix`, `modules/tool-options.nix` | Shared `nixboot.firmware.*` and `nixboot.tools.*` options. |
| `modules/system-manager-systemd-boot.nix`, `modules/system-manager-loader.nix`, `modules/system-manager-cutover.nix` | The staged native systemd-boot/UKI backend. |
| `lib/` | Builders for UKIs, signing, PKI archives, TPM credentials, offline artifacts, the NVRAM registrar, retention, verification scripts, and shared boot facts. |
| `checks/` | Eval, build, image, signing, retention, and VM checks. |
| `docs/` | Reader-facing walkthrough, cloud-image notes, security and recovery notes, and FAQ. |
| `CONTRACT.md` | The option surface as a behavioral contract. |

## Licence

Outbound licence is `MIT OR Apache-2.0`. See `LICENSE-MIT` and `LICENSE-APACHE`; every source file carries `SPDX-License-Identifier: MIT OR Apache-2.0`.
