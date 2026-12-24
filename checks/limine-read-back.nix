# SPDX-License-Identifier: MIT OR Apache-2.0
# lib/mk-limine-read-back.nix against a boot partition as nixpkgs' Limine installer writes it, in both layouts it has
# had: the installed system as entry 1 (12.11), or the newest generation inside an open folder (12.9).
{ pkgs, nixpkgs, system }:
let
  readBack = esp: "${import ../lib/mk-limine-read-back.nix { inherit pkgs esp; run = "$NIX_BUILD_TOP"; }}/bin/nixboot-verify-limine";

  # NixOS' own program; its source is read when it runs, so the key can change under it
  appender = (import (nixpkgs + "/nixos/lib/eval-config.nix") {
    inherit system;
    modules = [{ boot.initrd.secrets."/etc/unlock.key" = "/$KEY"; }];
  }).config.system.build.initialRamdiskSecretAppender;

  toplevel = name: pkgs.runCommand "nixos-system-${name}" { } ''
    mkdir $out
    { yes "kernel of ${name}" || true; } | head -c 300000 > $out/kernel
    { yes "initrd of ${name}" || true; } | head -c 900000 > $out/initrd
    ln -s ${appender}/bin/append-initrd-secrets $out/append-initrd-secrets
  '';
in
pkgs.runCommand "nixboot-limine-read-back" { a = toplevel "a"; b = toplevel "b"; } ''
  set -euo pipefail
  # the sandbox's own file system in memory: the boot partition has to be a mount point
  esp=/dev/shm
  export KEY=''${NIX_BUILD_TOP#/}/key

  put() { # FILE NAME: onto the boot partition; prints how an entry names it
    cp -f "$1" "$esp/limine/kernels/$2"
    chmod u+w "$esp/limine/kernels/$2"
    echo "boot():/limine/kernels/$2$([ "$sums" = no ] || echo "#$(b2sum < "$1" | cut -d' ' -f1)")"
  }
  entry() { # SYSTEM
    rm -f secrets
    "$1/append-initrd-secrets" secrets
    echo "comment: NixOS, built on 2026-01-01 00:00:00"
    echo "protocol: linux"
    echo "kernel_path: $(put "$1/kernel" "$(basename "$1")-bzImage")"
    echo "cmdline: init=$1/init loglevel=4 panic=30"
    echo "module_path: $(put "$1/initrd" "$(basename "$1")-initrd")"
    echo "module_path: $(put secrets "$(basename "$1")-secrets")"
  }
  install() { # LAYOUT: system b is installed, system a is the one before it
    rm -rf "$esp/limine"
    mkdir -p "$esp/limine/kernels"
    echo key-1 > key
    {
      echo "timeout: 5"
      case $1 in
        first) echo "default_entry: 1"; echo "/NixOS"; entry "$b"; echo "/+NixOS generations"; echo "//Generation 2"; entry "$b" ;;
        folder) echo "default_entry: 2"; echo "/+NixOS default profile"; echo "//Generation 2"; entry "$b" ;;
        spare) echo "default_entry: 3"; echo "/+NixOS default profile"; echo "//+Generation 2"; echo "///Default"; entry "$b"; echo "///spare"; entry "$a" ;;
      esac
      echo "//Generation 1"
      entry "$a"
      printf '\n# NixOS boot entries end here'
    } > "$esp/limine/limine.conf"
  }
  good() { # NAME [SYSTEM]
    [ "$(${readBack "/dev/shm"} "''${@:2}")" = "$b" ] || { echo "$layout, $1: refused"; exit 1; }
    echo "ok: $layout, $1"
  }
  bad() { # NAME WORDS [SYSTEM]
    if ${readBack "/dev/shm"} "''${@:3}" > said 2>&1 || ! grep -qF "$2" said; then
      echo "$layout, $1: wanted a FAIL with '$2', got:"; cat said; exit 1
    fi
    echo "ok: $layout, $1: $(grep FAIL said)"
  }

  for layout in first folder spare; do
    kernels=$esp/limine/kernels/$(basename "$b")
    sums=yes
    install $layout; good "whole"; good "whole and the one named" "$b"
    bad "another system was installed" "the first entry starts $b, not $a" "$a"
    sed -i 's/^default_entry: .*/default_entry: 5/' "$esp/limine/limine.conf"; bad "another entry is the default" "the default entry is 5"
    for file in bzImage initrd secrets; do
      install $layout; truncate -s -1 "$kernels-$file"; bad "cut $file" "$kernels-$file is not whole"
      install $layout; rm "$kernels-$file"; bad "no $file" "$kernels-$file is missing"
    done
    install $layout; echo key-2 > key; bad "old key" "$kernels-secrets does not hold the initrd secrets of today"
    install $layout; rm key; bad "the key cannot be read" "the initrd secrets of $b cannot be read"
    install $layout; sed -i '/-secrets/d' "$esp/limine/limine.conf"; bad "an entry without secrets" "the first entry has no initrd secrets"
    rm "$esp/limine/limine.conf"; bad "no menu" "limine.conf is missing"

    sums=no
    install $layout; good "whole, without checksums"
    truncate -s -1 "$kernels-bzImage"; bad "cut kernel, without checksums" "is not the kernel of $b"
    install $layout; truncate -s -1 "$kernels-initrd"; bad "cut initrd, without checksums" "is not the initrd of $b"
    install $layout; truncate -s -1 "$kernels-secrets"; bad "cut secrets, without checksums" "does not hold the initrd secrets of today"
  done

  mkdir boot
  if ${readBack "$NIX_BUILD_TOP/boot"} 2> said || ! grep -q "is not mounted" said; then cat said; exit 1; fi
  echo "ok: not mounted"
  touch $out
''
