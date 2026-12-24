# SPDX-License-Identifier: MIT OR Apache-2.0
# nixboot.trial in a VM with systemd-boot under OVMF: the machine starts as a system without boot counting, and every
# later system is delivered to it the way a receiver does it (nix-env --set, switch-to-configuration).
{ pkgs, nixpkgs, system, trialModule }:
let
  common = { lib, config, options, ... }: {
    virtualisation.useBootLoader = true;
    virtualisation.useEFIBoot = true;
    virtualisation.memorySize = 2048;
    virtualisation.cores = 2;
    # nixpkgs removed the switch on newer releases: set it only where it is still an option
    boot.initrd.systemd = lib.optionalAttrs (options.boot.initrd.systemd.enable.visible or true) { enable = true; };
    boot.loader.systemd-boot.enable = true;
    boot.loader.systemd-boot.configurationLimit = 3;
    boot.loader.efi.canTouchEfiVariables = true;
    boot.loader.timeout = 1;
    networking.hostName = "machine";
    # a machine whose loader is installed again at every start
    systemd.services.ensure-bootloader = {
      wantedBy = [ "multi-user.target" ];
      after = [ "local-fs.target" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${config.systemd.package}/bin/bootctl --esp-path=/boot --no-variables --graceful install";
        SuccessExitStatus = "0 1";
      };
    };
  };

  trial = {
    imports = [ trialModule ];
    nixboot.trial = {
      enable = true;
      # "late": healthy only some time after the start, once the test says so
      healthCheck = [ "${pkgs.runtimeShell}" "-c" "test ! -e /etc/health-red && { test ! -e /etc/health-late || test -e /run/health-late-ok; }" ];
      # long enough for a slow (emulated) start to confirm itself
      initrdDeadline = "4min";
      systemDeadline = "9min";
      panicSeconds = 5;
      healthRetrySeconds = 5;
    };
  };

  variant = name: extra: (import "${nixpkgs}/nixos/lib/eval-config.nix" {
    inherit system;
    modules = [
      "${nixpkgs}/nixos/modules/virtualisation/qemu-vm.nix"
      "${nixpkgs}/nixos/modules/testing/test-instrumentation.nix"
      { nixpkgs.pkgs = pkgs; }
      common
      trial
      { environment.etc."which".text = name; }
      extra
    ];
  }).config.system.build.toplevel;

  # an initrd that never reaches the real root
  stuckService = script: {
      wantedBy = [ "initrd.target" ];
      requiredBy = [ "initrd-root-fs.target" ];
      before = [ "sysroot.mount" "initrd-root-fs.target" ];
      unitConfig.DefaultDependencies = false;
      serviceConfig = {
        Type = "oneshot";
        TimeoutStartSec = "infinity";
        StandardOutput = "journal+console";
      };
      inherit script;
  };
  stuck = script: { config, ... }: {
    boot.initrd.systemd.extraBin.systemd-ask-password = "${config.systemd.package}/bin/systemd-ask-password";
    boot.initrd.systemd.services.stuck = stuckService script;
  };
  hang = stuck "echo HANG-MARKER; sleep infinity";
  # a new system with a spare entry (a specialisation), whose main entry alone hangs
  spared = { lib, config, ... }: {
    specialisation.generic-kernel.configuration.environment.etc."which".text = lib.mkForce "spared-spare";
    boot.initrd.systemd.services.stuck = lib.mkIf (!config.isSpecialisation) (stuckService "echo SPARED-MARKER; sleep infinity");
  };

  # A restart that stands still: systemd's last program has sent its kill signals and waits for this hook, which stops
  # the process that would end it after 90 s.
  standsStill = { pkgs, ... }: {
    nixboot.restartDeadline = { enable = true; stopSeconds = 90; resetSeconds = 360; };
    systemd.shutdown.stands-still = standHook;
    boot.initrd.systemd.contents."/etc/systemd/system-shutdown/stands-still".source = standHook;
    boot.initrd.systemd.storePaths = [ pkgs.runtimeShell "${pkgs.coreutils}/bin/sleep" ];
  };
  standHook = pkgs.writeShellScript "stands-still" ''
    echo STANDS-STILL-MARKER > /dev/kmsg
    kill -STOP $PPID
    exec ${pkgs.coreutils}/bin/sleep infinity
  '';

  systems = {
    new = variant "new" { };
    new2 = variant "new2" { };
    red = variant "red" { environment.etc."health-red".text = ""; };
    late = variant "late" { environment.etc."health-late".text = ""; };
    spared = variant "spared" spared;
    # every loader entry is worded anew, the proven system's too
    renamed = variant "renamed" { system.nixos.distroName = "NixOS-reworded"; };
    hang = variant "hang" hang;
    redstill = variant "redstill" { imports = [ standsStill ]; environment.etc."health-red".text = ""; };
    hangstill = variant "hangstill" { imports = [ standsStill hang ]; };
    # waits for a key that never comes
    nokey = variant "nokey" (stuck "echo NOKEY-MARKER; systemd-ask-password --timeout=0 'disk key:'");
    # the initrd ends in emergency mode
    # the test harness panics on emergency mode; a real machine sits there, so the deadline must do it
    broken = variant "broken" ({ lib, config, ... }: {
      imports = [ (stuck "echo BROKEN-MARKER; exit 1") ];
      boot.initrd.systemd.services.panic-on-fail.enable = lib.mkForce false;
    });
    crash = variant "crash" (stuck "echo CRASH-MARKER; sleep 2; echo c > /proc/sysrq-trigger");
  }
  // builtins.listToAttrs (map (n: { name = "bad${n}"; value = variant "bad${n}" hang; }) [ "1" "2" "3" "4" "5" ]);
in
pkgs.testers.runNixOSTest {
  name = "nixboot-boot-trial";
  globalTimeout = 6 * 3600;
  nodes.machine = {
    imports = [ common ];
    system.switch.enable = true;
    environment.etc."which".text = "old";
    virtualisation.additionalPaths = builtins.attrValues systems;
  };
  testScript = ''
    systems = {${builtins.concatStringsSep ", " (map (n: ''"${n}": "${systems.${n}}"'') (builtins.attrNames systems))}}
    guid = "4a67b082-0a4c-41cf-b6c7-440b29bb8c4f"
    efidefault = f"/sys/firmware/efi/efivars/LoaderEntryDefault-{guid}"
    efipreferred = f"/sys/firmware/efi/efivars/LoaderEntryPreferred-{guid}"
    profile = "/nix/var/nix/profiles/system"
    entrydir = "/boot/loader/entries"

    def start():
        machine.start(allow_reboot=True)

    def which():
        machine.wait_for_unit("multi-user.target", timeout=900)
        return machine.succeed("cat /etc/which").strip()

    def reboot():
        machine.shutdown()
        start()

    def reset():
        machine.succeed("sync")
        machine.crash()
        start()

    def entries():
        return machine.succeed(f"ls {entrydir}").split()

    def entry_of(name):
        path = machine.succeed(f"grep -l 'init={systems[name]}/init' {entrydir}/*.conf").strip()
        return path.rsplit("/", 1)[1]

    def ident(name):
        # an entry's name without its boot counter: what the loader and bootctl call it
        entry = entry_of(name)
        return entry.split("+")[0] + ".conf" if "+" in entry else entry

    def profile_systems():
        return sorted(machine.succeed(f"for l in {profile}-*-link; do readlink -f $l; done").split())

    def switch(name, verb="boot"):
        target = systems[name]
        machine.succeed(f"nix-env -p {profile} --set {target} && {target}/bin/switch-to-configuration {verb} >&2", timeout=900)

    def confirmed():
        machine.wait_until_succeeds("systemctl is-active systemd-bless-boot.service", timeout=600)
        assert "+" not in entry_of(which()), entries()

    def two_entries(proven_entry, incoming):
        got = entries()
        assert sorted(got) == sorted([proven_entry, entry_of(incoming)]), got

    def fails_in_initrd_then_reset(marker, fallback):
        machine.shutdown()
        start()
        machine.wait_for_console_text(marker, timeout=900)
        machine.sleep(5)
        machine.crash()
        start()
        assert which() == fallback

    def restarts_by_itself(marker, fallback, reaches_userland=False):
        machine.shutdown()
        start()
        if reaches_userland:
            machine.wait_for_unit("multi-user.target", timeout=900)
        machine.wait_for_console_text(marker, timeout=1500)
        machine.connected = False
        assert which() == fallback

    start()
    assert which() == "old"
    old_system = machine.succeed("readlink -f /run/current-system").strip()
    with subtest("1: a healthy new system is confirmed and stays after a reset"):
        switch("new")
        machine.succeed("grep -qx 'preferred .*' /boot/loader/loader.conf")
        assert entry_of("new").endswith("+1.conf"), entries()
        # the proven system stays bootable and uncounted, though its entry was written anew
        systems["old"] = old_system
        assert "+" not in entry_of("old"), entries()
        reboot()
        assert which() == "new"
        confirmed()
        # the deadline on a confirmed system does nothing
        boot_id = machine.succeed("cat /proc/sys/kernel/random/boot_id")
        machine.succeed("systemctl start nixboot-trial-deadline.service")
        machine.sleep(20)
        assert machine.succeed("cat /proc/sys/kernel/random/boot_id") == boot_id
        reset()
        assert which() == "new"
        print("RESULT 1 healthy: PASS")

    with subtest("2: a new system that hangs in the initrd, reset: the proven one"):
        new_entry = entry_of("new")
        switch("hang")
        two_entries(new_entry, "hang")
        assert profile_systems() == sorted([systems["new"], systems["hang"]]), profile_systems()
        fails_in_initrd_then_reset("HANG-MARKER", "new")
        assert entry_of("hang").endswith("+0-1.conf"), entries()
        print("RESULT 2 hang and reset: PASS")

    with subtest("3: a receiver run after the fallback keeps the failed entry marked bad"):
        failed = entry_of("hang")
        switch("hang", "switch")
        assert entry_of("hang") == failed, entries()
        reboot()
        assert which() == "new"
        # and a receiver's rollback after a failed health check brings the previous system back
        switch("red", "switch")
        machine.succeed(f"test $(readlink -f /nix/var/nix/gcroots/nixboot-trial/previous) = {systems['new']}")
        machine.succeed(f"nix-env --rollback -p {profile}; nix-env -p {profile} --set {systems['new']} && {systems['new']}/bin/switch-to-configuration switch >&2", timeout=900)
        assert profile_systems() == [systems["new"]], profile_systems()
        assert entry_of("new") == new_entry, entries()
        print("RESULT 3 receiver after fallback: PASS")

    with subtest("4: a default entry stored in the firmware is cleared and the proven system stays reachable"):
        switch("hang")
        stored = ident("hang")
        machine.succeed(f"bootctl set-default {stored} && bootctl set-preferred {stored}")
        machine.succeed(f"test -e {efidefault} && test -e {efipreferred}")
        switch("bad1")
        machine.fail(f"test -e {efidefault}")
        machine.fail(f"test -e {efipreferred}")
        # one stored after the switch: loader.conf's "preferred" still wins the first start, and the stored entry only
        # decides once that system is marked bad. It is cleared again when a system comes up.
        machine.succeed(f"bootctl set-default {ident('new')}")
        fails_in_initrd_then_reset("HANG-MARKER", "new")
        machine.wait_until_fails(f"test -e {efidefault}", timeout=300)
        print("RESULT 4 firmware default: PASS")

    with subtest("5: installing the loader again changes nothing"):
        switch("new2")
        before = (entries(), machine.succeed("cat /boot/loader/loader.conf"))
        machine.succeed("bootctl --esp-path=/boot --no-variables --graceful install")
        assert (entries(), machine.succeed("cat /boot/loader/loader.conf")) == before
        reboot()
        assert which() == "new2"
        confirmed()
        print("RESULT 5 loader installed again: PASS")

    new2_entry = entry_of("new2")

    with subtest("6: a failed health check: the deadline restarts into the proven system"):
        switch("red")
        two_entries(new2_entry, "red")
        restarts_by_itself("not confirmed in time", "new2", reaches_userland=True)
        assert entry_of("red").endswith("+0-1.conf"), entries()
        print("RESULT 6 health red: PASS")

    with subtest("7: no disk key: the deadline in the initrd restarts into the proven system"):
        switch("nokey")
        restarts_by_itself("still in the initrd at the deadline", "new2")
        print("RESULT 7 no disk key: PASS")

    with subtest("7b: the restart by which a deadline leaves a failed system stands still: the forced reset"):
        for name, in_system in (("redstill", True), ("hangstill", False)):
            seen = machine.get_console_log().count("STANDS-STILL-MARKER")
            switch(name)
            restarts_by_itself("forcing the reset", "new2", reaches_userland=in_system)
            assert machine.get_console_log().count("STANDS-STILL-MARKER") > seen, name
            print(f"RESULT 7b {name}: PASS")

    with subtest("8: five unconfirmed systems with the same fault: one failure"):
        for n in range(1, 6):
            switch(f"bad{n}")
            two_entries(new2_entry, f"bad{n}")
        fails_in_initrd_then_reset("HANG-MARKER", "new2")
        print("RESULT 8 five bad: PASS")

    with subtest("9: power loss right after a switch: the new system is tried once"):
        switch("bad1")
        machine.crash()
        start()
        machine.wait_for_console_text("HANG-MARKER", timeout=900)
        machine.sleep(5)
        machine.crash()
        start()
        assert which() == "new2"
        print("RESULT 9 power loss: PASS")

    with subtest("10: a kernel crash restarts by itself"):
        switch("crash")
        restarts_by_itself("CRASH-MARKER", "new2")
        print("RESULT 10 kernel crash: PASS")

    with subtest("11: emergency mode in the initrd still meets the deadline"):
        switch("broken")
        restarts_by_itself("still in the initrd at the deadline", "new2")
        print("RESULT 11 initrd emergency: PASS")

    with subtest("12: a new system with a spare entry: the second start is the proven system, not the spare"):
        switch("spared")
        fails_in_initrd_then_reset("SPARED-MARKER", "new2")
        print("RESULT 12 spare entry: PASS")

    with subtest("13: a system that becomes healthy late is still confirmed"):
        switch("late")
        reboot()
        assert which() == "late"
        machine.sleep(45)
        machine.fail("systemctl is-active systemd-bless-boot.service")
        machine.succeed("touch /run/health-late-ok")
        confirmed()
        reset()
        assert which() == "late"
        print("RESULT 13 late health: PASS")

    with subtest("14: power cut while the loader writer has no entry left"):
        target = systems["renamed"]
        env = "--setenv=PATH=/run/current-system/sw/bin --collect"
        machine.succeed("sync")
        # stop the writer at the moment every entry of its own is gone, let the disk settle, cut the power. The wait
        # and the stop are shell builtins: the writer puts the first new entry down only milliseconds later
        cut = "\n".join([
            'until pid=$(pgrep -f "bin/systemd-boo[t]"); do :; done',
            f'while set -- {entrydir}/nixos-*; [ -e "$1" ]; do :; done',
            'kill -STOP $pid',
            'sync',
            'touch /root/stopped',
        ])
        machine.succeed(f"cat > /root/cut.sh <<'END'\n{cut}\nEND")
        machine.succeed(f"systemd-run {env} --unit=cut sh /root/cut.sh")
        machine.succeed(f"systemd-run {env} --unit=sw sh -c 'nix-env -p {profile} --set {target} && {target}/bin/switch-to-configuration boot'")
        machine.wait_until_succeeds("test -e /root/stopped", timeout=600)
        assert entries() == ["proven.conf"], entries()
        machine.crash()
        start()
        assert which() == "late"
        # the next switch gives the proven system its own entry back and drops the copy
        switch("renamed")
        assert "proven.conf" not in entries() and len(entries()) == 2, entries()
        print("RESULT 14 cut while writing: PASS")
  '';
}
