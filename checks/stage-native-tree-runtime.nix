# SPDX-License-Identifier: MIT OR Apache-2.0
# Runtime proof of the kernel-tree choice the stage script makes (lib/sysmgr-stage.nix,
# `nativeKernelTreeFunction`): the SAME text the unit renders, pointed at a scratch modules
# directory and a stand-in `pacman -Qqo`. The eval checks only match substrings of the script; this
# one runs the decision, in both directions.
{ pkgs }:
let
  stageLib = import ../lib/sysmgr-stage.nix {
    inherit pkgs;
    inherit (pkgs) lib;
    # Unused by the function under test; the module's other bindings stay unevaluated.
    cfg = null;
    cmdlineFile = null;
    loaderConfFile = null;
  };

  treeFunction = stageLib.nativeKernelTreeFunction {
    modulesDir = "$PWD/modules";
    pacman = "$PWD/bin/pacman";
  };
in
{
  system-manager-stage-native-tree = pkgs.runCommand "nixboot-system-manager-stage-native-tree" { } ''
    set -euo pipefail
    shopt -s nullglob

    mkdir -p bin
    # Only ever called as: pacman -Qqo <tree>/pkgbase. Owned means the tree is listed in $OWNED,
    # the way a tree installed by a package is in the package's file list and a restored one is not.
    cat > bin/pacman <<'EOF'
    #!${pkgs.runtimeShell}
    [ "$1" = -Qqo ] || exit 2
    tree="$(dirname "$2")"
    grep -qxF "$tree" "$OWNED"
    EOF
    chmod +x bin/pacman

    ${treeFunction}

    # tree <release> <pkgbase> [owned]: one module tree, owned by a package or not.
    reset_host() { rm -rf modules; mkdir modules; : > owned; export OWNED="$PWD/owned"; }
    tree() {
      mkdir -p "modules/$1"
      printf '%s\n' "$2" > "modules/$1/pkgbase"
      if [ "''${3:-}" = owned ]; then printf '%s\n' "$PWD/modules/$1" >> owned; fi
    }

    # run_case <name> <want-rc> <want-tree-or-empty>
    run_case() {
      local name="$1" want_rc="$2" want_tree="$3" got rc=0
      got="$(native_kernel_tree linux-cachyos 2> stderr)" || rc=$?
      if [ "$rc" -ne "$want_rc" ]; then
        echo "$name: exit $rc, wanted $want_rc"; cat stderr; exit 1
      fi
      if [ "$got" != "$want_tree" ]; then
        echo "$name: chose '$got', wanted '$want_tree'"; exit 1
      fi
      echo "ok: $name"
    }

    # One installed kernel: the plain case stays the plain case.
    reset_host
    tree 7.3.8-1-cachyos linux-cachyos owned
    run_case "one owned tree" 0 "$PWD/modules/7.3.8-1-cachyos"

    # The case this exists for: the new tree is owned, the running kernel's restored one is not.
    reset_host
    tree 7.3.6-3-cachyos linux-cachyos
    tree 7.3.8-1-cachyos linux-cachyos owned
    run_case "restored old tree beside the owned new one" 0 "$PWD/modules/7.3.8-1-cachyos"

    # Order of the directory listing must not matter: the owned tree sorts first here.
    reset_host
    tree 7.3.8-1-cachyos linux-cachyos owned
    tree 7.3.9-1-cachyos linux-cachyos
    run_case "owned tree listed first" 0 "$PWD/modules/7.3.8-1-cachyos"

    # Another kernel package's tree is not this pkgbase, owned or not.
    reset_host
    tree 6.18.67-1-cachyos-lts linux-cachyos-lts owned
    tree 7.3.8-1-cachyos linux-cachyos owned
    run_case "other pkgbase beside it is ignored" 0 "$PWD/modules/7.3.8-1-cachyos"

    # "Exactly one" survives: nothing owned is a refusal, not a guess.
    reset_host
    tree 7.3.6-3-cachyos linux-cachyos
    tree 7.3.8-1-cachyos linux-cachyos
    run_case "two trees, none owned" 1 ""
    grep -q 'found 0' stderr || { echo "two unowned trees: the refusal does not say 0"; cat stderr; exit 1; }

    reset_host
    tree 6.18.67-1-cachyos-lts linux-cachyos-lts owned
    run_case "only another pkgbase installed" 1 ""

    # Two owned trees of one pkgbase is a state pacman does not produce; refuse it all the same.
    reset_host
    tree 7.3.6-3-cachyos linux-cachyos owned
    tree 7.3.8-1-cachyos linux-cachyos owned
    run_case "two owned trees" 1 ""
    grep -q 'found 2' stderr || { echo "two owned trees: the refusal does not say 2"; cat stderr; exit 1; }

    # A directory without a pkgbase file (leftover, depmod debris) is skipped, not an error.
    reset_host
    mkdir -p modules/stray
    tree 7.3.8-1-cachyos linux-cachyos owned
    run_case "directory without pkgbase" 0 "$PWD/modules/7.3.8-1-cachyos"

    touch $out
  '';
}
