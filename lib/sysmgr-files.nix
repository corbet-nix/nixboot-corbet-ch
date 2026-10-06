# SPDX-License-Identifier: MIT OR Apache-2.0
# lib/sysmgr-files.nix -- staged config files (cmdline, loader.conf, pacman hooks).
#
# Plain builders over explicitly passed inputs (never `_module.args`).
{
  pkgs,
  lib,
  cfg,
}:
let
  cmdlineFile = pkgs.writeText "nixboot-kernel-cmdline" "${cfg.kernelCmdline}\n";
  loaderConfFile = pkgs.writeText "nixboot-loader.conf" ''
    default ${cfg.loader.default}
    timeout ${toString cfg.loader.timeout}
    editor ${if cfg.loader.editor then "yes" else "no"}
  '';

  # Pacman owns the native kernel packages on a system-manager host, so it is the event source
  # for UKI regeneration. The hook is deliberately absent until the explicit stage gate is on:
  # before a local staged-loader test, no package upgrade may create a second boot path.
  pacmanHookFile = pkgs.writeText "95-nixboot-systemd-boot.hook" ''
    [Trigger]
    Operation = Install
    Operation = Upgrade
    Type = Path
    Target = usr/lib/modules/*/pkgbase

    [Trigger]
    Operation = Install
    Operation = Upgrade
    Type = Path
    Target = usr/lib/systemd/boot/efi/systemd-bootx64.efi

    [Action]
    Description = NixBoot: rebuild declared UKIs after native boot artifact update
    When = PostTransaction
    Depends = systemd
    Depends = mkinitcpio
    Exec = /usr/bin/systemctl restart nixboot-systemd-boot-stage.service
  '';
  # NOTE: `restart`, not `start`. The stage unit is a RemainAfterExit oneshot, and `start`
  # on an already-succeeded oneshot is a no-op. With `start`, a kernel update landing while
  # the previous stage run is still recorded as active silently rebuilds nothing: the ESP
  # keeps the previous UKI while pacman deletes its module tree, and the next boot of that
  # UKI fails mounting anything backed by a module (observed 2026-09-16: `unknown filesystem
  # type vfat` on /boot -> emergency mode). Same rationale as the 96-hook below.

  # Read by an operator and by anything that aggregates host health. /run, not /var, on purpose:
  # the fact this file states is scoped to the current boot and a reboot is what resolves it, so a
  # copy surviving into the next boot could only ever be a lie. It exists at all because the
  # journal is not a durable channel here — a system-manager host may run a volatile journal, and
  # on the host this check was written for `systemctl status` answered a 22-hour-old failure with
  # "journal has been rotated since unit was started, output may be incomplete".
  bootedKernelStatusFile = "/run/nixboot/booted-kernel";

  # Pacman owns the native kernel packages, so the transaction that replaces a module tree is the
  # only precise moment to re-ask this question. Ordered after the stage hook (95-) so a staged UKI
  # rebuild and this check report against the same post-transaction state. `restart`, not `start`:
  # the unit is a RemainAfterExit oneshot, and `start` on an already-succeeded oneshot is a no-op,
  # which would leave the previous run's verdict standing after the very event that invalidated it.
  # `Remove` is a trigger too — uninstalling a kernel deletes a module tree exactly like an upgrade.
  bootedKernelHookText = ''
    [Trigger]
    Operation = Install
    Operation = Upgrade
    Operation = Remove
    Type = Path
    Target = usr/lib/modules/*/pkgbase

    [Action]
    Description = NixBoot: re-check whether the booted kernel still matches the installed one
    When = PostTransaction
    Depends = systemd
    Exec = /usr/bin/systemctl restart nixboot-booted-kernel-verify.service
  '';

  bootedKernelHookFile = pkgs.writeText "96-nixboot-booted-kernel.hook" bootedKernelHookText;

in
{
  inherit
    cmdlineFile
    loaderConfFile
    pacmanHookFile
    bootedKernelStatusFile
    bootedKernelHookText
    bootedKernelHookFile
    ;
}
