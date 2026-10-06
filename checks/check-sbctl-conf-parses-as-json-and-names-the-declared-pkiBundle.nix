# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-none-unsigned,
  cfg-sb-stable,
  ...
}:
(check "sbctl-conf-parses-as-json-and-names-the-declared-pkiBundle" (
  let
    raw = cfg-sb-stable.environment.etc."sbctl/sbctl.conf".text;
    # Parsed rather than string-compared: builtins.toJSON emits JSON, JSON is a strict
    # subset of YAML, so a successful fromJSON is a machine proof that sbctl's YAML
    # parser can read this file -- exactly the property the old hand-written template
    # lacked. Comparing exact bytes instead would pin builtins.toJSON's spacing and key
    # order, which is not the property under test.
    #
    # The shape guard is load-bearing and deliberately NOT builtins.tryEval: fromJSON's
    # parse failure is a C++-level exception tryEval does not catch, so handing it the
    # old TOML-shaped `keydir = "..."` aborts the entire suite with a raw
    # json.exception.parse_error rather than reporting this one check red. Verified by
    # reintroducing that exact text and watching it happen. `&&` short-circuits and
    # `parsed` is lazy, so requiring a JSON object first keeps the realistic regression
    # -- builtins.toJSON swapped back for a hand-rolled template -- a NAMED failure with
    # the offending bytes in `detail`, which is the whole point of a check suite.
    looksJson = lib.hasPrefix "{" raw && lib.hasSuffix "}" raw;
    parsed = builtins.fromJSON raw;
  in
  looksJson
  && parsed.keydir == "/nix/lanzaboote/pki/keys"
  && parsed.guid == "/nix/lanzaboote/pki/GUID"
) "rendered /etc/sbctl/sbctl.conf: ${cfg-sb-stable.environment.etc."sbctl/sbctl.conf".text}")

# The gate, both directions. sbctlCompat (true) and keySource ("stable") are BOTH
# satisfied by their own defaults, so before pkiBundle joined the condition, every host
# that merely enabled nixboot got this file containing the literal path "null/keys" --
# cfg-none-unsigned is exactly that host, and asserts the file is now absent entirely.
