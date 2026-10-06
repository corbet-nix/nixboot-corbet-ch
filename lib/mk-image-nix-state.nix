# SPDX-License-Identifier: MIT OR Apache-2.0
# Seed the database and generation at build time; never repair them at first boot.
{
  config,
  pkgs,
  cfg,
  toplevel,
  closure,
}:
pkgs.runCommand "${cfg.imageName}-nix-state"
  {
    # `config.nix.package` on purpose, not `pkgs.nix`: the database is written
    # by the exact Nix that will later read it, so its schema version cannot
    # disagree with the running system's.
    nativeBuildInputs = [
      config.nix.package
      pkgs.sqlite
    ];
  }
  ''
    set -euo pipefail

    # NIX_STATE_DIR redirects only Nix's BOOKKEEPING into the build directory.
    # The store directory is left alone at /nix/store, so the paths recorded
    # in the database are the paths the booted system will actually see. The
    # closure is present in the sandbox (closureInfo's output references every
    # path in it), so this registers metadata for files that really are there
    # rather than inventing entries.
    export HOME="$TMPDIR"
    export NIX_STATE_DIR="$TMPDIR/state"
    install -d -m 0755 "$NIX_STATE_DIR"
    nix-store --load-db < ${closure}/registration

    # `--load-db` stamps registrationTime from the wall clock, which would
    # make two bakes of one identical closure produce different image bytes.
    # Flatten it to SOURCE_DATE_EPOCH. The checkpoint then folds the
    # write-ahead log back into the database file, so the single file copied
    # out below really is the whole database and not most of it.
    sqlite3 "$NIX_STATE_DIR/db/db.sqlite" \
      "UPDATE ValidPaths SET registrationTime = $SOURCE_DATE_EPOCH; PRAGMA wal_checkpoint(TRUNCATE);"

    # 0444 is not a preference, it is what these files WILL be: Nix strips
    # every write bit when it seals an output, so writing 0644 here would only
    # misdescribe the result. It is also not the mode that reaches the image.
    # systemd-repart copies a source's mode along with its contents, but
    # nixpkgs runs it under `fakeroot`, whose chmod wrapper ORs the owner-write
    # bit back in — so a 0444 source lands as 0644 and a 0555 directory as
    # 0755, which is exactly what a normal NixOS install carries. Measured on
    # the built artifact, not assumed; if that ever stops holding, the database
    # is still root-owned and the Nix daemon is root, so it stays writable.
    install -D -m 0444 "$NIX_STATE_DIR/db/db.sqlite" "$out/db/db.sqlite"
    install -D -m 0444 "$NIX_STATE_DIR/db/schema" "$out/db/schema"

    # Generation 1 of the system profile, in the shape `nix-env --set` leaves
    # behind: an absolute link into the store per generation, and a RELATIVE
    # `system` link naming the current one. `nix-env`'s own generation
    # bookkeeping is nothing but this naming convention, so writing the links
    # directly gives a profile the next `--set` extends and `--rollback`
    # returns to. Everything under /nix/var/nix/profiles is also a GC root in
    # its own right, which is what stops consequence 3 above.
    install -d -m 0755 "$out/profiles"
    ln -s ${toplevel} "$out/profiles/system-1-link"
    ln -s system-1-link "$out/profiles/system"
  ''
