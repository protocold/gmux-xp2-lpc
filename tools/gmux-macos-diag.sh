#!/bin/sh
OUT="$HOME/Desktop/gmux-macos-diag.txt"
{
  echo '=== sw_vers ==='
  sw_vers
  echo
  echo '=== system_profiler displays ==='
  system_profiler SPDisplaysDataType 2>&1
  echo
  echo '=== loaded relevant kexts ==='
  kextstat 2>/dev/null | grep -Ei 'AppleMuxControl|AppleGraphicsControl|AppleBacklight|AppleIntelFramebuffer|AppleIntelSNB|AMDRadeon|ATI' || true
  echo
  echo '=== AppleMuxControl ==='
  ioreg -rc AppleMuxControl -l 2>&1
  echo
  echo '=== AppleGraphicsControlBacklight ==='
  ioreg -rc AppleGraphicsControlBacklight -l 2>&1
  echo
  echo '=== AppleGraphicsControlBacklightNub ==='
  ioreg -rc AppleGraphicsControlBacklightNub -l 2>&1
  echo
  echo '=== AppleBacklightDisplay ==='
  ioreg -rc AppleBacklightDisplay -l 2>&1
  echo
  echo '=== IOFramebuffer ==='
  ioreg -rc IOFramebuffer -l 2>&1
  echo
  echo '=== IODisplayConnect ==='
  ioreg -rc IODisplayConnect -l 2>&1
  echo
  echo '=== display-related IOService plane excerpt ==='
  ioreg -p IOService -l 2>&1 | grep -B8 -A35 -E 'AppleMuxControl|AppleGraphicsControlBacklight|AppleBacklightDisplay|IODisplayConnect|AppleIntelFramebuffer|display0' || true
} > "$OUT" 2>&1
echo "wrote $OUT"
