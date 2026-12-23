# SPDX-License-Identifier: MIT OR Apache-2.0
# modules/shutdown-swap.nix -- swap stays on while the machine shuts down.
#
# systemd stops every swap unit with the shutdown, beside the services. swapoff then reads everything swapped out
# back into memory while the programs that own it are still running: minutes on a loaded machine, or a timeout.
# Nothing gains from it. systemd's last program switches swap off itself, after it has ended every process, when the
# swapped pages of those processes are already free.
{ config, lib, pkgs, utils, ... }:
let
  cfg = config.nixboot.shutdown;
  random = lib.filter (sw: sw.randomEncryption.enable) config.swapDevices;
in
{
  options.nixboot.shutdown.keepSwap = lib.mkEnableOption ''
    leaving swap on until every process has ended, instead of switching it off beside the stopping services. It covers
    every swap unit, whatever declared it, including the mapping a randomly encrypted swap sits on. A swap FILE on a
    file system that is unmounted at shutdown is still switched off with that file system'';

  config = lib.mkIf cfg.keepSwap {
    # a drop-in for the unit TYPE: fstab, gpt and zram generated swaps are covered alike. DefaultDependencies=no takes
    # away Conflicts=umount.target (the stop); the one ordering worth keeping is put back. Running swap units get the
    # new dependencies with the daemon-reload of a switch, nothing is stopped or restarted.
    systemd.packages = [
      (pkgs.writeTextDir "lib/systemd/system/swap.d/10-nixboot-keep-at-shutdown.conf" ''
        [Unit]
        DefaultDependencies=no
        Before=swap.target
      '')
    ];

    # NixOS closes the random-key mapping when this unit is stopped for the shutdown; under a swap that stays on
    # that only fails
    systemd.services = lib.listToAttrs (map
      (sw: lib.nameValuePair "mkswap-${sw.deviceName}" {
        conflicts = lib.mkForce [ ];
        before = lib.mkForce [ "${utils.escapeSystemdPath sw.realDevice}.swap" ];
      })
      random);
  };
}
