# SPDX-License-Identifier: MIT OR Apache-2.0
# Preserve the existing unit identity for consumers and recovery checks.
{ config, lib, ... }:
let
  runtimeNixStateDir = "/nix/var/nix";
in
{
  config = lib.mkIf config.nixboot.imageArtifact.disk.enable {
    systemd.services.nixvps-store-registration = {
      description = "Prove the Nix store database and system profile describe this system";
      wantedBy = [ "multi-user.target" ];
      # Ordering only, deliberately not `requires`: /nix rides on the root
      # filesystem the initrd already mounted, so a local-fs.target failure
      # elsewhere must not be reported as a store-registration failure. This
      # unit has exactly one meaning and should never acquire a second one.
      after = [ "local-fs.target" ];
      unitConfig.ConditionPathExists = "/run/current-system";
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      path = [ config.nix.package ];
      # `--check-validity` is the load-bearing choice here, and the reason is the
      # exact shape the original defect wore. On a system with an empty database
      # `nix-store --query --requisites <path>` prints NOTHING and exits 0: it
      # answers "that closure contains no paths" where the truth is "I have never
      # heard of that path". Every check built on `--requisites` therefore PASSES
      # on a broken box — which is how this went unnoticed until a deploy
      # measured a 3 KiB change as five gigabytes. `--check-validity` asks the
      # question directly and fails when the answer is no.
      #
      # What this proves: a generation exists, and both it and the running system
      # are paths Nix accounts for. What it deliberately does NOT attempt: an
      # audit of the whole closure. A database truncated part-way through has no
      # runtime tell — Nix computes `--requisites` FROM the database, so a
      # database that has forgotten half the closure reports a small closure, not
      # an error, and the only way to call that wrong is to compare against an
      # expected path count. The bake cannot supply one that stays true: the
      # image's own generation is exactly what `nix-collect-garbage
      # --delete-older-than` is supposed to remove later, so a baked-in
      # expectation would turn into a permanent false alarm on a healthy node.
      # Better a check with an honest boundary than one that cries wolf.
      script = ''
        fail() {
          echo "nixvps: $*" >&2
          echo "nixvps: this system's Nix store is not registered with Nix. Deploys will" >&2
          echo "nixvps: re-send the whole closure instead of a delta, rollback has no" >&2
          echo "nixvps: generation to return to, and garbage collection considers the" >&2
          echo "nixvps: running system garbage." >&2
          exit 1
        }

        profile=${runtimeNixStateDir}/profiles/system
        [ -L "$profile" ] || fail "$profile is not a symlink — there are no generations"

        profileTarget=$(readlink -f "$profile") \
          || fail "$profile does not resolve"
        nix-store --check-validity "$profileTarget" \
          || fail "the system profile names $profileTarget, which Nix does not know"

        system=$(readlink -f /run/current-system) \
          || fail "/run/current-system does not resolve"
        nix-store --check-validity "$system" \
          || fail "the running system is $system, which Nix does not know"
      '';
    };
  };
}
