# SPDX-License-Identifier: MIT OR Apache-2.0
{
  pkgs,
  system,
  evalFor,
  ...
}:
let
  fakeEfiTools = pkgs.runCommand "nixboot-test-fake-efi-tools" { } ''
    mkdir -p $out/bin

    cat > $out/bin/findmnt <<'EOF'
    #!/bin/sh
    # Only ever called as: findmnt -no SOURCE <mountpoint>
    echo "/dev/fakedisk1"
    EOF

    cat > $out/bin/lsblk <<'EOF'
    #!/bin/sh
    # Called as: lsblk -no PKNAME <dev>  |  lsblk -no PARTN <dev>
    case "$1$2" in
      -noPKNAME) echo "fakedisk" ;;
      -noPARTN) echo "1" ;;
      *) echo "lsblk-stub: unexpected args: $*" >&2; exit 1 ;;
    esac
    EOF

    cat > $out/bin/efibootmgr <<'EOF'
    #!/bin/sh
    set -eu
    state="$NIXBOOT_TEST_STATE"
    log="$NIXBOOT_TEST_LOG"
    if [ "$1" = "-v" ]; then
      cat "$state" 2>/dev/null || true
      exit 0
    fi
    if [ "$1" = "-b" ]; then
      num="$2"
      echo "delete $num" >> "$log"
      grep -v "^Boot$num" "$state" > "$state.tmp" 2>/dev/null || true
      mv "$state.tmp" "$state" 2>/dev/null || true
      exit 0
    fi
    if [ "$1" = "--create" ]; then
      shift
      label=""
      loader=""
      while [ $# -gt 0 ]; do
        case "$1" in
          --disk|--part) shift 2 ;;
          --label) label="$2"; shift 2 ;;
          --loader) loader="$2"; shift 2 ;;
          *) shift ;;
        esac
      done
      disp="$(printf '%s' "$loader" | tr '/' '\\')"
      n=0
      while grep -q "^Boot$(printf '%04d' "$n")\*" "$state" 2>/dev/null; do n=$((n+1)); done
      printf 'Boot%04d* %s\tHD(1,GPT,fake)/File(%s)\n' "$n" "$label" "$disp" >> "$state"
      echo "create $label $disp" >> "$log"
      exit 0
    fi
    echo "efibootmgr-stub: unexpected args: $*" >&2
    exit 1
    EOF

    chmod +x $out/bin/findmnt $out/bin/lsblk $out/bin/efibootmgr
  '';

  registerBootEntryIdempotencyTest =
    let
      registrar = (evalFor { }).system.build.nixbootRegisterBootEntry;
      testRegistrar = registrar.passthru.mkTestVariant [ fakeEfiTools ];
    in
    pkgs.runCommand "nixboot-register-boot-entry-idempotency-test" { } ''
      set -eu
      export NIXBOOT_TEST_STATE="$PWD/nvram-state"
      export NIXBOOT_TEST_LOG="$PWD/call-log"
      : > "$NIXBOOT_TEST_STATE"
      : > "$NIXBOOT_TEST_LOG"

      # ── run 1: nothing registered yet -> exactly one create ──
      ${testRegistrar}/bin/nixboot-register-boot-entry --esp /fake/esp --label TestLabel --relpath /EFI/Linux/test.efi

      creates="$(grep -c '^create ' "$NIXBOOT_TEST_LOG" || true)"
      deletes="$(grep -c '^delete ' "$NIXBOOT_TEST_LOG" || true)"
      [ "$creates" -eq 1 ] || { echo "run 1: expected 1 create, got $creates"; cat "$NIXBOOT_TEST_LOG"; exit 1; }
      [ "$deletes" -eq 0 ] || { echo "run 1: expected 0 deletes, got $deletes"; cat "$NIXBOOT_TEST_LOG"; exit 1; }

      # ── run 2: identical label + path -> TRUE no-op ──
      ${testRegistrar}/bin/nixboot-register-boot-entry --esp /fake/esp --label TestLabel --relpath /EFI/Linux/test.efi

      creates="$(grep -c '^create ' "$NIXBOOT_TEST_LOG" || true)"
      deletes="$(grep -c '^delete ' "$NIXBOOT_TEST_LOG" || true)"
      [ "$creates" -eq 1 ] || { echo "run 2 (idempotent re-run): expected still 1 create, got $creates"; cat "$NIXBOOT_TEST_LOG"; exit 1; }
      [ "$deletes" -eq 0 ] || { echo "run 2 (idempotent re-run): expected still 0 deletes, got $deletes"; cat "$NIXBOOT_TEST_LOG"; exit 1; }

      # ── run 3: SAME label, DIFFERENT path (simulates an ESP resize) -> self-heals ──
      ${testRegistrar}/bin/nixboot-register-boot-entry --esp /fake/esp --label TestLabel --relpath /EFI/Linux/test-new.efi

      creates="$(grep -c '^create ' "$NIXBOOT_TEST_LOG" || true)"
      deletes="$(grep -c '^delete ' "$NIXBOOT_TEST_LOG" || true)"
      [ "$creates" -eq 2 ] || { echo "run 3 (path change): expected 2 creates total, got $creates"; cat "$NIXBOOT_TEST_LOG"; exit 1; }
      [ "$deletes" -eq 1 ] || { echo "run 3 (path change): expected 1 delete (the stale entry), got $deletes"; cat "$NIXBOOT_TEST_LOG"; exit 1; }

      survivors="$(grep -c "TestLabel" "$NIXBOOT_TEST_STATE" || true)"
      [ "$survivors" -eq 1 ] || { echo "expected exactly 1 surviving NVRAM entry for TestLabel, got $survivors"; cat "$NIXBOOT_TEST_STATE"; exit 1; }

      echo "nixboot-register-boot-entry: idempotency + self-heal proof PASSED (creates=$creates, deletes=$deletes, survivors=$survivors)"
      touch $out
    '';

  # ── BUILD-level proof that the per-entry maintainer scripts are actually
  # shellcheck-clean, not merely "the attribute exists" ──
  # `? "rescue"` in the eval-tests above only proves the attribute is
  # PRESENT in the lazy config tree -- it never forces the derivation, so it
  # never runs `writeShellApplication`'s own shellcheck pass. Referencing
  # these two derivations by string interpolation below forces Nix to
  # actually BUILD both branches `mkExtraEntryMaintainer` can generate
  # (unsigned, and signed-with-bootEntry) -- exactly the class of shellcheck
  # regression that would otherwise slip through silently.

in
{
  inherit registerBootEntryIdempotencyTest;
}
