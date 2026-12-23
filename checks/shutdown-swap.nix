# SPDX-License-Identifier: MIT OR Apache-2.0
# nixboot.shutdown.keepSwap in a VM: little memory, a filled swap on a slow disk, a service that takes its time to
# stop. The same restart with and without the option.
{ pkgs, shutdownSwapModule }:
let
  # holds the given MiB of incompressible memory; "stay" keeps it until the process is ended
  eat = pkgs.writeScript "eat" ''
    #!${pkgs.python3}/bin/python3
    import os, sys, time
    held = [bytearray(os.urandom(1 << 20)) for _ in range(int(sys.argv[1]))]
    if sys.argv[2:] == ["stay"]:
        open("/run/hog-ready", "w").close()
        time.sleep(10**6)
  '';
  common = {
    imports = [ shutdownSwapModule ];
    virtualisation.memorySize = 1024;
    # a slow swap disk: reading swapped pages back takes long, as on a loaded machine
    virtualisation.emptyDiskImages = [{ size = 2048; driveConfig.driveExtraOpts."throttling.bps-read" = "4194304"; }];
    swapDevices = pkgs.lib.mkVMOverride [{
      device = "/dev/vdb";
      randomEncryption = { enable = true; cipher = "aes-xts-plain64"; };
    }];
    boot.initrd.availableKernelModules = [ "dm_crypt" ];
    boot.kernelModules = [ "dm_crypt" "xts" ];
    environment.systemPackages = [ (pkgs.runCommand "eat" { } "mkdir -p $out/bin; ln -s ${eat} $out/bin/eat") ];
    # like a container runtime: the unit stops at once, what it started lives on until systemd's last program
    systemd.services.hog.serviceConfig = { ExecStart = "${eat} 600 stay"; KillMode = "none"; };
  };
in
pkgs.testers.runNixOSTest {
  name = "nixboot-shutdown-swap";
  nodes.plain = common;
  nodes.kept = { imports = [ common ]; nixboot.shutdown.keepSwap = true; };
  skipTypeCheck = true;
  # compressed swap in memory: its setup unit would reset the device when stopped
  nodes.zram = {
    imports = [ shutdownSwapModule ];
    virtualisation.memorySize = 1024;
    nixboot.shutdown.keepSwap = true;
    zramSwap.enable = true;
  };
  testScript = ''
    import time

    # after a restart the guest did by itself, the driver's shell channel may hold the greeting of an earlier boot:
    # wait for the boot on the console, then exchange a marker so that the channel is in step again
    def reconnect(node):
        import select, time
        node.wait_for_console_text("Reached target .*Multi-User", timeout=1800)
        marker = f"SYNC-{time.monotonic_ns()}"
        seen = b""
        for _ in range(60):
            node.shell.send(f"echo {marker[:2]}$9{marker[2:]}\n".encode())
            end = time.monotonic() + 5
            while marker.encode() not in seen and time.monotonic() < end:
                if select.select([node.shell], [], [], 1)[0]:
                    seen += node.shell.recv(65536)
            if marker.encode() in seen:
                break
        assert marker.encode() in seen, seen[-500:]
        while select.select([node.shell], [], [], 3)[0]:
            node.shell.recv(65536)
        node.connected = True


    def measure(node):
        node.start(allow_reboot=True)
        node.wait_for_unit("multi-user.target")
        node.succeed("swapon --show | grep -q dm-")
        node.succeed("systemctl start hog")
        node.wait_until_succeeds("test -e /run/hog-ready", timeout=900)
        # pushes the hog out to swap and leaves memory free again, as after a busy hour
        node.succeed("eat 750", timeout=900)
        used = int(node.succeed("awk '/SwapTotal/{t=$2} /SwapFree/{f=$2} END{print t-f}' /proc/meminfo"))
        assert used > 150000, used
        conflicts = node.succeed("systemctl show -P Conflicts $(systemctl list-units --type=swap --plain --no-legend | awk '{print $1}')")
        before = node.succeed("cat /proc/sys/kernel/random/boot_id")
        # waits on the console must only see what comes after this restart
        while not node.last_lines.empty():
            node.last_lines.get()
        began = time.monotonic()
        node.execute("systemctl reboot --no-block")
        node.connected = False
        reconnect(node)
        took = time.monotonic() - began
        node.wait_for_unit("multi-user.target")
        assert node.succeed("cat /proc/sys/kernel/random/boot_id") != before
        node.succeed("swapon --show | grep -q dm-")
        node.fail("dmesg | grep -E 'recovering journal|recovery complete|orphan cleanup'")
        print(node.succeed("journalctl -b -1 -o short-monotonic | grep -E 'Deactivat.*swap|swap.*Deactivat|System Reboot|Stopping Swap|hog.service' | tail -8 || true"))
        node.shutdown()
        return took, used // 1024, conflicts.split()

    zram.start(allow_reboot=True)
    zram.wait_for_unit("multi-user.target")
    zram.succeed("swapon --show | grep -q zram")
    while not zram.last_lines.empty():
        zram.last_lines.get()
    zram.execute("systemctl reboot --no-block")
    zram.connected = False
    reconnect(zram)
    zram.wait_for_unit("multi-user.target")
    zram.succeed("swapon --show | grep -q zram")
    print("ZRAM-LOG", zram.succeed("journalctl -b -1 | grep -E -i 'zram|swap' | tail -15"))
    print("RESULT zram swap kept, restart and back: PASS")
    zram.shutdown()

    slow, used_plain, c_plain = measure(plain)
    fast, used_kept, c_kept = measure(kept)
    print(f"RESULT without the option: {slow:.0f} s with {used_plain} MiB in swap; conflicts {c_plain}")
    print(f"RESULT with the option: {fast:.0f} s with {used_kept} MiB in swap; conflicts {c_kept}")
    assert "umount.target" in c_plain and "umount.target" not in c_kept
    assert fast + 25 < slow, (fast, slow)
  '';
}
