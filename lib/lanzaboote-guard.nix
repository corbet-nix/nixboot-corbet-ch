# SPDX-License-Identifier: MIT OR Apache-2.0
# lib/lanzaboote-guard.nix -- the ONE place nixboot decides whether the optional lanzaboote
# backend is present in the consuming evaluation.
#
# `boot.lanzaboote.*` is not a stock NixOS option; the separate lanzaboote flake's NixOS module
# declares it. nixboot must stay usable on hosts that never compose that module (systemd-boot,
# limine, none), so it may only DEFINE `boot.lanzaboote.*` values when those options exist.
#
# Why a structural `options` test and not `lib.mkIf`: the NixOS module system reports a
# definition of an undeclared option as an error even when the definition is wrapped in
# `mkIf false` (the unmatched-definition check runs before conditions are discharged). Only an
# attribute set that never contains the path avoids the error. `options` is the merged option
# DECLARATION tree, independent of `config`, so branching on it cannot recurse.
#
# A plain function of explicitly passed inputs, like lib/boot-facts.nix.
{ lib, options }:
rec {
  # Does this evaluation declare the `boot.lanzaboote` option tree?
  composed = lib.hasAttrByPath [ "boot" "lanzaboote" ] options;

  # `writes { enable = ...; pkiBundle = ...; }` yields `{ boot.lanzaboote = { ... }; }` when the
  # lanzaboote module is composed and `{ }` otherwise. Put the result in its own `lib.mkMerge`
  # element of `config`; keep each value individually conditional with `lib.mkIf` on the nixboot
  # setting that needs it, so a write exists only for the feature that asked for it.
  writes = defs: lib.optionalAttrs composed { boot.lanzaboote = defs; };

  # Message shared by the assertion in modules/nixboot.nix and the docs, so the instruction the
  # operator sees at eval time is the one the contract promises.
  composeMessage = ''
    nixboot.loader.program = "lanzaboote" requires the lanzaboote NixOS module (it declares the
    boot.lanzaboote.* options) to be composed into this host: add
    `inputs.lanzaboote.nixosModules.lanzaboote` (github:nix-community/lanzaboote) to the host's
    modules, next to nixboot's own module. nixboot does not import or depend on that flake itself,
    so hosts on systemd-boot, limine or none never need it; pick another loader.program if this
    host should not use lanzaboote.
  '';
}
