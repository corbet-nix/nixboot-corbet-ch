# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-sb-autogenerate, ... }:
(check "sbctl-conf-not-written-for-autogenerate-keys"
  (!(cfg-sb-autogenerate.environment.etc ? "sbctl/sbctl.conf"))
  "lanzaboote writes this file itself on autogenerate hosts -- two definitions of one /etc path is a build failure"
)

# B9's "config file for an absent tool" warning has to track the WRITE, not merely the
# sbctlCompat flag. Before the pkiBundle condition existed it fired on hosts that never
# got the file at all, announcing a write that does not happen -- a warning that cries
# wolf is the same class of bug as a check that does, just quieter.
