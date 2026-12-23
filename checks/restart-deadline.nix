# SPDX-License-Identifier: MIT OR Apache-2.0
# nixboot.restartDeadline in a VM: restarts that stand still end by themselves, a clean one is left alone.
{ pkgs, restartDeadlineModule }:
let
  common = {
    imports = [ restartDeadlineModule ];
    virtualisation.memorySize = 1024;
    nixboot.restartDeadline = {
      enable = true;
      # the unit's own reset must be what ends the hung cases here
      stopSeconds = 90;
      resetSeconds = 360;
    };
  };
in
pkgs.testers.runNixOSTest {
  name = "nixboot-restart-deadline";
  nodes.machine = {
    imports = [ common ];
    virtualisation.emptyDiskImages = [ 256 ];
    environment.systemPackages = [ pkgs.e2fsprogs pkgs.lvm2 ];
    boot.kernelModules = [ "dm_mod" ];
  };
  # systemd's last program never comes back: the kill rounds are over and no restart call is made
  nodes.stuck = { lib, pkgs, ... }: {
    imports = [ common ];
    systemd.shutdownRamfs.contents."/shutdown".source = lib.mkForce (pkgs.writeShellScript "stuck-shutdown" ''
      echo "STUCK-LAST-STAGE" > /dev/kmsg
      while :; do ${pkgs.coreutils}/bin/sleep 3600; done
    '');
    systemd.shutdownRamfs.storePaths = [ "${pkgs.runtimeShell}" "${pkgs.coreutils}/bin/sleep" ];
  };
  skipTypeCheck = true;
  testScript = ''
    import time

    forced = "forcing the reset"

    def boot_id(node):
        return node.succeed("cat /proc/sys/kernel/random/boot_id").strip()

    def restart(node):
        before = boot_id(node)
        while not node.last_lines.empty():
            node.last_lines.get()
        node.execute("systemctl reboot --no-block")
        node.connected = False
        return before, time.monotonic()

    def back(node, before, began):
        # the driver's shell waits only five minutes for a greeting: see the boot on the console first
        node.wait_for_console_text("Reached target .*Multi-User", timeout=900)
        node.wait_for_unit("multi-user.target", timeout=900)
        assert boot_id(node) != before
        return time.monotonic() - began

    def clean_root(node):
        node.fail("dmesg | grep -E 'recovering journal|recovery complete|orphan cleanup'")

    machine.start(allow_reboot=True)
    machine.wait_for_unit("multi-user.target")

    with subtest("a clean restart is not cut short and unmounts everything"):
        before, began = restart(machine)
        machine.wait_for_console_text("All filesystems unmounted", timeout=120)
        took = back(machine, before, began)
        assert took < 360, took
        clean_root(machine)
        console = machine.get_console_log()
        assert forced not in console, "the deadline cut a clean restart short"
        assert "marked to be excluded from killing" not in console, "the waiting process holds the root file system"
        print(f"RESULT clean restart: PASS ({took:.0f} s)")

    with subtest("a unit that does not stop"):
        machine.succeed(
            "systemd-run --unit=nostop -p TimeoutStopSec=infinity -p KillMode=none "
            "-p 'ExecStop=/run/current-system/sw/bin/sleep infinity' sleep infinity"
        )
        before, began = restart(machine)
        took = back(machine, before, began)
        # reboot.target's limit ends this one (stopSeconds), before the forced reset is due
        assert 85 < took < 150, took
        clean_root(machine)
        print(f"RESULT unit that does not stop: PASS ({took:.0f} s, ended by the limit of reboot.target)")

    with subtest("a mount that does not go"):
        machine.succeed(
            "dmsetup create hung --table \"0 $(blockdev --getsz /dev/vdb) linear /dev/vdb 0\" && "
            "mkfs.ext4 -q /dev/mapper/hung && mkdir -p /hung && mount /dev/mapper/hung /hung && "
            "echo dirty > /hung/file && dmsetup suspend --noflush --nolockfs hung"
        )
        before, began = restart(machine)
        took = back(machine, before, began)
        assert took < 800, took
        clean_root(machine)
        by = "the forced reset" if forced in machine.get_console_log() else "systemd's own limits"
        print(f"RESULT mount that does not go: PASS (back after {took:.0f} s, ended by {by})")

    machine.shutdown()

    with subtest("systemd's last program stands still"):
        stuck.start(allow_reboot=True)
        stuck.wait_for_unit("multi-user.target")
        stuck.succeed("echo survives > /var/written && sync")
        before, began = restart(stuck)
        stuck.wait_for_console_text("STUCK-LAST-STAGE", timeout=300)
        stuck.wait_for_console_text(forced, timeout=600)
        took = back(stuck, before, began)
        assert 340 < took < 900, took
        stuck.succeed("grep -q survives /var/written")
        clean_root(stuck)
        print(f"RESULT last stage stands still: PASS ({took:.0f} s), root file system clean")
        stuck.crash()
  '';
}
