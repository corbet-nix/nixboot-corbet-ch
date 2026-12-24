# SPDX-License-Identifier: MIT OR Apache-2.0
# lib/mk-limine-read-back.nix -- reads back what the next cold start through Limine finds on the boot partition.
#
#   nixboot-verify-limine [SYSTEM]
#
# Prints the system that start gives. Fails with one FAIL line unless the default entry is the first one (and starts
# SYSTEM, when that is named), every file it names is there and whole, and its initrd secrets are the ones this machine
# has now: with an older key the next start would wait in its initrd.
{ pkgs, esp, run ? "/run" }:
pkgs.writeShellApplication {
  name = "nixboot-verify-limine";
  runtimeInputs = [ pkgs.coreutils pkgs.diffutils pkgs.libarchive pkgs.util-linux ];
  text = ''
    esp="${esp}"
    conf=$esp/limine/limine.conf
    fail() { echo "FAIL  limine: $1" >&2; exit 1; }

    mountpoint -q "$esp" || fail "$esp is not mounted"
    [ -r "$conf" ] || fail "$conf is missing"

    # The first entry that starts something. Limine counts the lines of its menu from 1, the open folders above included.
    number=0 default="" system="" kernel="" modules=()
    while read -r key value || [ -n "$key" ]; do
      case $key in
        default_entry:) default=''${default:-$value} ;;
        /*)
          [ -z "$kernel" ] || break
          number=$((number + 1))
          ;;
        kernel_path:) kernel=$value ;;
        module_path:) modules+=("$value") ;;
        cmdline:)
          system=''${value#*init=}
          system=''${system%%/init*}
          ;;
      esac
    done < "$conf"
    [ -n "$kernel" ] || fail "$conf starts no system"
    [ "''${default:-1}" = "$number" ] || fail "the default entry is ''${default:-1}, the first system is entry $number"
    [ $# -eq 0 ] || [ "$system" = "$(readlink -f "$1")" ] || fail "the first entry starts $system, not $1"

    # Sets `file` to what an entry's path names, and holds it against the checksum beside that path.
    read_back() {
      file=$esp''${1#boot():}
      file=''${file%%#*}
      [ -s "$file" ] || fail "$file is missing or empty"
      # from the disk, not from what its writer left in memory
      dd if="$file" iflag=nocache count=0 status=none || true
      case $1 in
        *"#"*) [ "$(b2sum < "$file")" = "''${1#*#}  -" ] || fail "$file is not whole" ;;
      esac
    }
    read_back "$kernel"
    cmp -s "$file" "$system/kernel" || fail "$file is not the kernel of $system"
    read_back "''${modules[0]-}"
    cmp -s "$file" "$system/initrd" || fail "$file is not the initrd of $system"
    secrets=""
    for module in "''${modules[@]:1}"; do
      read_back "$module"
      case $file in *-secrets) secrets=$file ;; esac
    done

    # Names and contents only: the bytes of the archive also depend on its maker's umask and time zone.
    contents() { bsdtar -cf - --format=mtree --options='!all,type,sha256' "@$1"; }
    # in memory and for root only
    work=$(mktemp -d "${run}/nixboot-verify.XXXXXX")
    trap 'rm -rf "$work"' EXIT
    TMPDIR=$work "$system/append-initrd-secrets" "$work/now" || fail "the initrd secrets of $system cannot be read here"
    if [ -e "$work/now" ]; then
      now=$(contents "$work/now") || fail "the initrd secrets of $system cannot be read here"
      [ -n "$secrets" ] || fail "the first entry has no initrd secrets"
      [ "$(contents "$secrets")" = "$now" ] || fail "$secrets does not hold the initrd secrets of today"
    fi

    echo "$system"
  '';
}
