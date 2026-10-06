# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-none-unsigned, ... }:
(check "sbctl-conf-not-written-without-a-pkiBundle" (
  !(cfg-none-unsigned.environment.etc ? "sbctl/sbctl.conf")
) "a host with no secureBoot.pkiBundle still got /etc/sbctl/sbctl.conf")
