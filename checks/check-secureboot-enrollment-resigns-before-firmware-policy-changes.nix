# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  lib,
  nixbootSource,
  check,
  ...
}:
(check "secureboot/enrollment-resigns-before-firmware-policy-changes" (
  let
    atEnrollment = lib.splitString "sbctl enroll-keys --disable-landlock" nixbootSource;
    beforeEnrollment = builtins.head atEnrollment;
  in
  builtins.length atEnrollment == 2 && lib.hasInfix "bootInstaller}" beforeEnrollment
) "nixboot-enroll-sb must invoke system.build.installBootLoader before sbctl enroll-keys")
