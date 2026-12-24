# SPDX-License-Identifier: MIT OR Apache-2.0
# nixboot.trial with Limine, in a VM under SeaBIOS: `nixboot-kexec` starts every new system, and whatever goes wrong the
# old one comes back, because the boot partition goes on naming it. The initrd opens a LUKS volume with a key that only
# its initrd secrets carry. At the end nixboot.verify.limine: a cut file, a wrong entry, an old key.
{ pkgs, nixpkgs, system, nixbootModule }:
let
  key = pkgs.writeText "unlock.key" "the key of the volume";

  common = { lib, options, pkgs, ... }: {
    imports = [ nixbootModule ];
    config = lib.mkMerge [
      (lib.optionalAttrs (options.boot.initrd.systemd.enable.visible or true) { boot.initrd.systemd.enable = true; })
      {
        virtualisation.useBootLoader = true;
        virtualisation.useBIOSBoot = true;
        virtualisation.memorySize = 2048;
        virtualisation.cores = 2;
        virtualisation.emptyDiskImages = [ 64 ];
        networking.hostName = "machine";
        environment.systemPackages = [ pkgs.cryptsetup pkgs.jq ];

        # a machine that starts from BIOS and could start from UEFI
        nixboot.enable = true;
        nixboot.loader = {
          program = "limine";
          efiVariables = "removable";
          biosDevice = "/dev/vda";
          fileChecksums = "enforce";
          timeout = 1;
        };
        nixboot.verify.limine = true;
        nixboot.restartDeadline.enable = true;
        nixboot.trial = {
          enable = true;
          # /var/hold: the test holds the confirmation back
          healthCheck = [ "${pkgs.runtimeShell}" "-c" "if [ -e /etc/health-red ] || [ -e /var/hold ]; then echo RED-LIGHT; exit 1; fi" ];
          healthRetrySeconds = 1;
          # long enough for a slow (emulated) start to confirm itself
          initrdDeadline = "4min";
          systemDeadline = "9min";
          panicSeconds = 5;
        };

        boot.initrd.secrets."/etc/unlock.key" = lib.mkDefault key;
        boot.initrd.kernelModules = [ "aes" "cbc" "xts" "hmac" "sha256" "dm_mod" "dm_crypt" "virtio_blk" ];
        boot.initrd.systemd.storePaths = [ "${pkgs.cryptsetup}/bin/cryptsetup" "${pkgs.coreutils}/bin/sleep" ];
        boot.initrd.systemd.services.unlock = {
          requiredBy = [ "initrd-root-fs.target" ];
          before = [ "initrd-root-fs.target" "sysroot.mount" ];
          after = [ "initrd-nixos-copy-secrets.service" ];
          unitConfig.DefaultDependencies = false;
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            TimeoutStartSec = "infinity";
            StandardOutput = "journal+console";
          };
          script = ''
            for i in {1..200}; do [ -b /dev/vdb ] && break; ${pkgs.coreutils}/bin/sleep 0.1; done
            # the test's first start: there is no volume yet
            ${pkgs.cryptsetup}/bin/cryptsetup isLuks /dev/vdb || exit 0
            if ! ${pkgs.cryptsetup}/bin/cryptsetup open --key-file /etc/unlock.key /dev/vdb data; then
              echo NOKEY-MARKER
              ${pkgs.coreutils}/bin/sleep infinity
            fi
          '';
        };
      }
    ];
  };

  variant = name: extra: (import "${nixpkgs}/nixos/lib/eval-config.nix" {
    inherit system;
    modules = [
      "${nixpkgs}/nixos/modules/virtualisation/qemu-vm.nix"
      "${nixpkgs}/nixos/modules/testing/test-instrumentation.nix"
      { nixpkgs.pkgs = pkgs; }
      common
      # in the initrd too: every system brings files of its own to the boot partition
      { environment.etc."which".text = name; boot.initrd.systemd.contents."/etc/which".text = name; }
      extra
    ];
  }).config.system.build.toplevel;

  systems = rec {
    new = variant "new" { };
    new2 = variant "new2" { };
    red = variant "red" { environment.etc."health-red".text = ""; };
    nokey = variant "nokey" { boot.initrd.secrets."/etc/unlock.key" = pkgs.writeText "unlock.key" "another key"; };
    hang = variant "hang" {
      boot.initrd.systemd.services.hang = {
        requiredBy = [ "initrd-root-fs.target" ];
        before = [ "initrd-root-fs.target" ];
        unitConfig.DefaultDependencies = false;
        serviceConfig = { Type = "oneshot"; TimeoutStartSec = "infinity"; StandardOutput = "journal+console"; };
        script = "echo HANG-MARKER; ${pkgs.coreutils}/bin/sleep infinity";
      };
    };
    # an initrd the kernel cannot read
    broken = pkgs.runCommand "nixos-system-broken" { } ''
      mkdir $out
      ln -s ${new}/* $out/
      rm $out/initrd
      { yes rubbish || true; } | head -c 1000000 > $out/initrd
    '';
  };
in
pkgs.testers.runNixOSTest {
  name = "nixboot-boot-trial-kexec";
  globalTimeout = 6 * 3600;
  skipTypeCheck = true;
  nodes.machine = {
    imports = [ common ];
    system.switch.enable = true;
    environment.etc."which".text = "old";
    virtualisation.additionalPaths = builtins.attrValues systems;
  };
  testScript = ''
    import json
    import select
    import time

    systems = {${builtins.concatStringsSep ", " (map (n: ''"${n}": "${systems.${n}}"'') (builtins.attrNames systems))}}
    profile = "/nix/var/nix/profiles/system"
    record = "/var/lib/nixboot/trial.json"
    limine = "/boot/limine"
    conf = f"{limine}/limine.conf"

    def start():
        machine.start(allow_reboot=True)

    def console(text):
        machine.wait_for_console_text(text, timeout=900)

    # after a restart the guest did by itself, the driver's shell channel may hold the greeting of an earlier boot:
    # wait for the boot on the console, then exchange a marker so that the channel is in step again
    def reconnect():
        console("Reached target .*Multi-User")
        marker = f"SYNC-{time.monotonic_ns()}"
        seen = b""
        for _ in range(60):
            machine.shell.send(f"echo {marker[:2]}$9{marker[2:]}\n".encode())
            end = time.monotonic() + 5
            while marker.encode() not in seen and time.monotonic() < end:
                if select.select([machine.shell], [], [], 1)[0]:
                    seen += machine.shell.recv(65536)
            if marker.encode() in seen:
                break
        assert marker.encode() in seen, seen[-500:]
        while select.select([machine.shell], [], [], 8)[0]:
            machine.shell.recv(65536)
        machine.connected = True

    def which():
        machine.wait_for_unit("multi-user.target", timeout=900)
        return machine.succeed("cat /etc/which").strip()

    def cycle():
        machine.crash()
        start()

    def boot_files():
        return machine.succeed("find /boot -type f -exec md5sum {} + | sort -k2")

    # sent without reading an answer: the machine may be gone, or greet anew, before the answer arrives
    def send(command):
        # waits on the console must only see what comes from here on
        while not machine.last_lines.empty():
            machine.last_lines.get()
        machine.shell.send(f"{{ {command}; }} > /dev/console 2>&1\n".encode())
        machine.connected = False

    def kexec(name):
        send(f"nixboot-kexec {systems[name]}")

    def refused(name, why):
        before = boot_files()
        for command in ("nixboot-kexec --check", "nixboot-kexec"):
            status, said = machine.execute(f"{command} {systems[name]} 2>&1")
            assert status == 3 and why in said, (command, status, said)
        assert machine.succeed("cat /sys/kernel/kexec_loaded").strip() == "0"
        assert boot_files() == before

    def verdict():
        machine.wait_until_fails(f"jq -e '.result == \"running\"' {record}", timeout=900)
        return json.loads(machine.succeed(f"cat {record}"))

    def fell_back(name, before, why, by_itself=True):
        if by_itself:
            reconnect()
        assert which() == "old"
        assert boot_files() == before, "the boot partition was written"
        said = verdict()
        print(f"DEBUG {name}: {said}")
        assert (said["result"], said["system"], said["previous"]) == ("fell back", systems[name], systems["old"]), said
        assert why in said["why"], said
        assert machine.succeed(f"readlink -f {profile}").strip() == systems["old"]
        machine.succeed("test -b /dev/mapper/data")

    start()
    systems["old"] = machine.succeed("readlink -f /run/current-system").strip()
    machine.succeed("cryptsetup luksFormat -q --pbkdf pbkdf2 --pbkdf-force-iterations 1000 /dev/vdb ${key}")
    machine.succeed(f"nix-env -p {profile} --set {systems['old']} && sync")
    cycle()
    assert which() == "old"
    machine.succeed("test -b /dev/mapper/data")
    assert machine.succeed("nixboot-verify-limine").strip() == systems["old"]
    machine.wait_until_succeeds("journalctl -b -u nixboot-verify | grep 'PASS  verify.limine'", timeout=300)
    machine.fail(f"test -e {record}")
    old = boot_files()
    refused("old", "that is no way back")
    machine.succeed(f"nixboot-kexec --check {systems['new']}")
    assert machine.succeed("cat /sys/kernel/kexec_loaded").strip() == "0"
    machine.fail(f"test -e {record}")
    assert boot_files() == old
    print("RESULT 0 Limine under BIOS, volume opened with the initrd secrets, no trial of what is installed: PASS")

    with subtest("2a: a hang before the initrd, ended by a power cycle"):
        kexec("new")
        console("Starting new kernel")
        cycle()
        fell_back("new", old, "never got to its health check", by_itself=False)
        print("RESULT 2a hang before the initrd, power cycle: PASS")

    with subtest("2b: a broken initrd"):
        kexec("broken")
        console("Kernel panic")
        fell_back("broken", old, "never got to its health check")
        print("RESULT 2b kernel panic, restarts by itself: PASS")

    with subtest("3: a hang in the initrd"):
        kexec("hang")
        console("HANG-MARKER")
        console("still in the initrd at the deadline")
        fell_back("hang", old, "never got to its health check")
        print("RESULT 3 hang in the initrd: PASS")

    with subtest("5: no key"):
        kexec("nokey")
        console("NOKEY-MARKER")
        console("still in the initrd at the deadline")
        fell_back("nokey", old, "never got to its health check")
        print("RESULT 5 no key: PASS")

    with subtest("4: unhealthy"):
        kexec("red")
        reconnect()
        assert which() == "red"
        assert boot_files() == old
        machine.wait_until_succeeds("journalctl -b -u nixboot-verify | grep 'SKIP  verify.limine'", timeout=300)
        console("not confirmed in time, restarting")
        machine.connected = False
        fell_back("red", old, "RED-LIGHT")
        assert "forcing the reset" not in machine.get_console_log()
        print("RESULT 4 unhealthy: PASS")

    with subtest("6a: the power goes while the new system is not confirmed"):
        machine.succeed("touch /var/hold && sync")
        kexec("new")
        reconnect()
        assert which() == "new"
        machine.wait_until_succeeds("journalctl -b -u nixboot-trial-health | grep RED-LIGHT", timeout=300)
        # nothing writes the boot partition meanwhile
        for action in ("boot", "switch"):
            said = machine.fail(f"{systems['new2']}/bin/switch-to-configuration {action} 2>&1")
            assert "a system is on trial" in said, said
        refused("new2", "a trial is running")
        cycle()
        fell_back("new", old, "cut off before it was confirmed", by_itself=False)
        print("RESULT 6a power cut while unconfirmed: PASS")

    with subtest("7: healthy, but the boot partition is not mounted"):
        kexec("new")
        reconnect()
        assert which() == "new"
        machine.succeed("umount /boot && rm /var/hold && sync")
        said = verdict()
        assert said["result"] == "not installed" and "/boot is not mounted" in said["why"], said
        assert which() == "new"
        cycle()
        assert which() == "old"
        assert boot_files() == old
        print("RESULT 7 not installed, the way back stays: PASS")

    with subtest("1: good"):
        kexec("new")
        reconnect()
        said = verdict()
        assert (said["result"], said["why"]) == ("good", ""), said
        assert which() == "new"
        assert machine.succeed("nixboot-verify-limine").strip() == systems["new"]
        cycle()
        assert which() == "new"
        machine.fail("grep -w nixboot.trial /proc/cmdline")
        machine.succeed("test -b /dev/mapper/data")
        machine.wait_for_unit("nixboot-verify.service")
        print("RESULT 1 good, stays after a power cycle: PASS")

    with subtest("6b: the power goes while the boot partition is written"):
        # The guest resets itself at a given point of the installation: nothing is flushed. Shell builtins only, and a
        # point that was too short to be seen ends with the next one.
        replaced = f"[ \"$menu\" != \"$(< {conf})\" ]"
        # point, how the shell sees it, whether the new system has to come up then
        points = [
            ("a file is being copied", f"set -- {limine}/kernels/*.tmp; [ -e \"$1\" ] || {replaced}", False),
            ("the menu is being written", f"[ -e {conf}.tmp ] || {replaced}", False),
            ("the menu has just been replaced", replaced, True),
            ("all is written and being read back", "set -- /run/nixboot-verify.*; [ -e \"$1\" ]", True),
        ]
        current = "new"
        for point, reached, written in points * 2:
            target = "new2" if current == "new" else "new"
            machine.succeed("touch /var/hold && sync")
            kexec(target)
            reconnect()
            assert which() == target
            send(f"menu=$(< {conf}); rm /var/hold; until {reached}; do :; done; echo b > /proc/sysrq-trigger")
            reconnect()
            got = which()
            said = verdict()
            print(f"RESULT 6b power cut, {point}: {got} instead of {current}, {said}")
            assert got == target or (got == current and not written), (point, got)
            assert said["result"] == ("good" if got == target else "fell back"), (point, said)
            assert machine.succeed("nixboot-verify-limine").strip() == systems[got]
            machine.succeed("test -b /dev/mapper/data")
            current = got
        print("RESULT 6b power cut during the installation: PASS")

    with subtest("read-back: a cut file, a wrong entry, an old key"):
        other = "new2" if current == "new" else "new"
        machine.succeed(f"cp -r {limine} /root/whole")
        name = systems[current].rsplit("/", 1)[1]
        spoilt = {
            "is not whole": f"truncate -s -1 {limine}/kernels/*bzImage",
            "the default entry is 9": f"sed -i 's/^default_entry: .*/default_entry: 9/' {conf}",
            "does not hold the initrd secrets of today": (
                f"rm -f /run/s; {systems['nokey']}/append-initrd-secrets /run/s; s=$(grep -om1 'kernels/[^#]*{name}-secrets' {conf}); cp /run/s {limine}/$s; "
                f"sed -i \"s/\\({name}-secrets\\)#[0-9a-f]*/\\1#$(b2sum < /run/s | cut -d' ' -f1)/\" {conf}"
            ),
        }
        for words, spoil in spoilt.items():
            machine.succeed(spoil)
            status, said = machine.execute("nixboot-verify-limine 2>&1")
            assert status == 1 and words in said, (words, status, said)
            machine.fail("systemctl restart nixboot-verify")
            refused(other, "the way back is not whole")
            machine.succeed(f"cp -r /root/whole/. {limine}/ && nixboot-verify-limine {systems[current]}")
            machine.succeed("systemctl restart nixboot-verify")
        status, said = machine.execute(f"nixboot-verify-limine {systems[other]} 2>&1")
        assert status == 1 and "the first entry starts" in said, (status, said)
        # a loader installation that leaves a cut file behind fails
        machine.succeed(f"truncate -s -1 {limine}/kernels/*bzImage")
        machine.fail(f"{systems[current]}/bin/switch-to-configuration boot")
        print("RESULT read-back: PASS")
  '';
}
