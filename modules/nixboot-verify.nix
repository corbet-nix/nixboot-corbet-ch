# SPDX-License-Identifier: MIT OR Apache-2.0
# modules/nixboot-verify.nix -- post-boot readback that every managed knob took.
#
# Composed into modules/nixboot.nix via `imports` (same `options.nixboot`
# namespace). Owns `verify.enable`, the `nixboot-verify` service (assembled
# from the per-domain shell-text builders in lib/verify-*-checks.nix, so no
# byte of the rendered script changes), and the boot-counting bless observer.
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
  inherit (facts)
    isSystemdBootFamily
    isLimine
    sbctlConfWritten
    ru
    sshPackage
    credName
    credEspPath
    pubEspPath
    ;
  limineReadBack = import ../lib/mk-limine-read-back.nix {
    inherit pkgs;
    esp = cfg.esp.mountPoint;
  };
  # nixpkgs' installer replaces limine-bios.sys and then ignores whether `limine bios-install` could write the boot
  # sectors. Limine starts nothing when the two are of different builds. So they are written once more and the status is
  # taken; Limine leaves them in memory, hence the sync.
  limineOptions = config.boot.loader.limine;
  biosSectors = lib.optionalString (limineOptions.biosSupport && limineOptions.biosDevice != "nodev") ''
    { ${lib.getExe' limineOptions.package "limine"} bios-install ${
      lib.escapeShellArgs (
        [ limineOptions.biosDevice ]
        ++ lib.optional (limineOptions.partitionIndex != null) (toString limineOptions.partitionIndex)
        ++ lib.optional limineOptions.force "--force"
      )
    } && ${pkgs.coreutils}/bin/sync ${lib.escapeShellArg limineOptions.biosDevice}; } \
      || { echo "FAIL  limine: the boot sectors of ${limineOptions.biosDevice} could not be written, the next start may find no loader" >&2; exit 1; }
  '';
  loaderChecks = import ../lib/verify-loader-checks.nix {
    inherit pkgs lib cfg isSystemdBootFamily isLimine limineReadBack;
  };
  espChecks = import ../lib/verify-esp-checks.nix {
    inherit pkgs lib cfg;
  };
  secureChecks = import ../lib/verify-secure-checks.nix {
    inherit pkgs lib cfg sbctlConfWritten ru sshPackage credName credEspPath pubEspPath;
  };
in
{
  options.nixboot = {
    ## ── Verify ───────────────────────────────────────────────────────────
    verify.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Run nixboot-verify after boot: read every managed boot knob back
        from the live system and log PASS/FAIL/SKIP per knob. Exists for
        the same reason nixpower-verify does, with a sharper edge here --
        requesting a boot setting is not evidence it took, and in this
        domain the evidence for a wrong setting often only appears at the
        NEXT boot, by which point the box may not come back up at all.
      '';
    };

    verify.limine = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Read back what the next cold start through Limine will find: the default entry is the installed system, every
        file it names is there and whole, and its initrd secrets are the ones this machine has now. Asked after every
        installation of the loader, which fails if the answer is no, and by nixboot-verify after every start. Puts the
        command `nixboot-verify-limine` on PATH. With `loader.biosDevice` the installation also fails when Limine's
        boot sectors cannot be written, which nixpkgs' installer ignores.
      '';
    };
  };
  config = lib.mkIf cfg.enable (lib.mkMerge [
    (lib.mkIf cfg.verify.limine {
      assertions = [{
        assertion = isLimine;
        message = "nixboot.verify.limine reads limine's menu back but loader.program = \"${cfg.loader.program}\". Drop it, or switch loader.program to \"limine\".";
      }];
      environment.systemPackages = [ limineReadBack ];
      # $1 is the system the installer was called with
      boot.loader.limine.extraInstallCommands = biosSectors + ''${lib.getExe limineReadBack} "$1" > /dev/null'';
    })
    {
          systemd.services.nixboot-verify = lib.mkIf cfg.verify.enable {
            description = "nixboot: read every managed boot knob back and report what actually took";
            wantedBy = [ "multi-user.target" ];
            # On an autogenerate host the first boot has no PKI until
            # generate-sb-keys finishes. Both units are reached around
            # multi-user.target, so target ordering alone leaves a real race:
            # verify can ask sbctl before the GUID/keydir exists and permanently
            # report a failed boot policy even though key generation succeeds a
            # moment later. Pull the producer in and order the readback after it.
            # Stable-key hosts have no such unit and keep the ordinary path.
            wants = lib.optional (
              cfg.secureBoot.enable && cfg.secureBoot.keySource == "autogenerate"
            ) "generate-sb-keys.service";
            after = [
              "multi-user.target"
            ]
            ++ lib.optional (
              cfg.secureBoot.enable && cfg.secureBoot.keySource == "autogenerate"
            ) "generate-sb-keys.service";
            serviceConfig = {
              Type = "oneshot";
              RemainAfterExit = true;
            };
            # `path`, not left to systemd's own per-unit default -- MEASURED live on a
            # real deployment: a plain `script = ...` service gets NixOS's baseline unit PATH
            # (coreutils/findutils/gnugrep/gnused/systemd only, confirmed via `systemctl cat`),
            # which does not include util-linux at all. Check 2 below shells out to a bare
            # `command -v findmnt` / `findmnt -n "$esp"` -- with no util-linux on this unit's PATH,
            # `command -v findmnt` ALWAYS fails, so Check 2 unconditionally takes its else branch
            # and prints "FAIL esp.mountPoint: $esp is not a mountpoint", regardless of whether the
            # ESP is actually mounted. It was: `findmnt /boot`, `mount`, and `/proc/self/mountinfo`
            # all agreed the ESP was mounted the whole time, `boot.mount` was `active (mounted)`,
            # and every OTHER check in the same run (generations.keep, extraEntries.*, remoteUnlock)
            # read real files under $esp successfully -- impossible if $esp were actually unmounted.
            # A check that can never pass on ANY consumer is worse than no check: it trains an
            # operator to stop reading a red unit, exactly the failure mode this module exists to
            # prevent. `pkgs.util-linux` fixes it unconditionally (findmnt is not behind any
            # `tools.*.enable` gate -- Check 2 always runs).
            #
            # sbctl/sbsigntool have the SAME bug for a DIFFERENT reason: `environment.systemPackages`
            # (above, gated on `cfg.tools.sbctl.enable` / `cfg.tools.sbsigntool.enable`) puts them on
            # the system-wide interactive-shell PATH, but systemd services do NOT inherit
            # `environment.systemPackages` -- so even with `tools.sbctl.enable = true`, Check 5's
            # `command -v sbctl` would still fail and print "SKIP ... sbctl is not on PATH
            # (tools.sbctl.enable is off)" while that option is actually ON, blaming the wrong
            # cause. Mirrored here, conditionally, so the `command -v` gates stay meaningful:
            # SKIP means the operator genuinely disabled the tool, not that this unit's PATH forgot
            # about it. `pkgs.systemd`/`pkgs.openssh` are NOT needed here -- Checks 1 and 8 already
            # call bootctl/systemd-creds/ssh-keygen via `${pkgs.X}/bin/Y` absolute interpolation
            # (immune to PATH by construction), the same pattern nixboot-seal-hostkey below uses via
            # its own `path` for systemd-creds/ssh-keygen. This `path` line only needs to cover the
            # tools THIS script still resolves by bare name.
            path =
              lib.optional cfg.tools.sbctl.enable pkgs.sbctl
              ++ lib.optional cfg.tools.sbsigntool.enable pkgs.sbsigntool
              ++ [ pkgs.util-linux ];
            script =
              ''
              set -uo pipefail   # no -e: a failed readback is data, not an engine crash
              fail=0
              esp="${cfg.esp.mountPoint}"

              ''
              + loaderChecks
              + espChecks
              + secureChecks
              + ''
              if [ "$fail" -ne 0 ]; then
                echo "nixboot-verify: at least one boot knob did not take. The setting was requested correctly and something declined or overrode it -- see the FAIL lines above. On this host the next real evidence of a wrong boot setting is the NEXT boot, so treat any FAIL here as urgent, not cosmetic."
                exit 1
              fi
              echo "nixboot-verify: every managed boot knob verified against the live system."
              '';
          };
          # systemd-bless-boot is ordered AFTER boot-complete.target by systemd itself. Observe
          # its successful completion through OnSuccess instead of adding an observer to
          # boot-complete.target (which would create target -> observer -> bless -> target).
          systemd.services.systemd-bless-boot =
            lib.mkIf (cfg.verify.enable && cfg.bootCounting.tries != null)
              {
                unitConfig.OnSuccess = "nixboot-verify-bless.service";
              };

          systemd.services.nixboot-verify-bless =
            lib.mkIf (cfg.verify.enable && cfg.bootCounting.tries != null)
              {
                description = "nixboot: verify boot counting was blessed after boot completion";
                after = [ "systemd-bless-boot.service" ];
                serviceConfig.Type = "oneshot";
                script = ''
                  set -uo pipefail
                  state="$(LC_ALL=C ${pkgs.systemd}/bin/systemctl show --value --property=ActiveState systemd-bless-boot.service 2>/dev/null || true)"
                  result="$(LC_ALL=C ${pkgs.systemd}/bin/systemctl show --value --property=Result systemd-bless-boot.service 2>/dev/null || true)"
                  if [ "$state" = active ] && [ "$result" = success ]; then
                    echo "PASS  bootCounting: systemd-bless-boot marked this boot good"
                  else
                    echo "FAIL  bootCounting: systemd-bless-boot completed in state='$state', result='$result'"
                    exit 1
                  fi
                '';
              };
    }
  ]);
}
