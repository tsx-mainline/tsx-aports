#!/bin/bash
# Host test of the key handling in the container steps of scripts/build.sh. It
# needs no network and no docker.
#   1. abuild must run apk with a copy of the keys (APK, --keys-dir). A recipe
#      that depends on tsx-keys installs and then purges the project key in
#      /etc/apk/keys, and abuild verifies the old index after the purge.
#   2. The copy comes after the last key is installed and before abuild runs.
#   3. The real tsx-keys recipe still owns a key under /etc/apk/keys (the case
#      that this test guards).
set -uo pipefail
HERE=$(cd "$(dirname "$0")/.." && pwd)   # scripts/tests -> scripts
REPO=$(cd "$HERE/.." && pwd)
N=0 F=0
ok() { echo "  ok: $*"; N=$((N + 1)); }
bad() { echo "  FAIL: $*"; F=$((F + 1)); }

B="$HERE/build.sh"
line() { grep -n -m1 -- "$1" "$B" | cut -d: -f1; }
copy=$(line 'cp /etc/apk/keys/\* /tsx-trusted-keys/')
export_=$(line "export APK='apk --keys-dir /tsx-trusted-keys'")
lastkey=$(line 'for k in /repo/common/tsx-keys/\*.rsa.pub')
extra=$(line "apk update >/dev/null$")
abuild=$(line 'abuild -F -r -P')
[ -n "$copy" ] && [ -n "$export_" ] && ok "build.sh copies the keys and sets APK" || bad "build.sh lacks the key copy or the APK setting"
[ -n "$copy" ] && [ -n "$lastkey" ] && [ -n "$abuild" ] && [ "$lastkey" -lt "$copy" ] && [ "$copy" -lt "$export_" ] && [ "$export_" -lt "$abuild" ] \
	&& ok "order: keys installed, keys copied, APK set, abuild" || bad "wrong order (keys $lastkey, copy $copy, APK $export_, abuild $abuild)"
grep -q 'etc/apk/keys' "$REPO/common/tsx-keys/APKBUILD" && ok "tsx-keys owns a file in /etc/apk/keys" || bad "tsx-keys no longer owns a key file (the test is out of date)"
echo "== $N ok, $F failed"; [ $F = 0 ] && echo PASS test-build-keys || echo FAIL test-build-keys; exit $F
