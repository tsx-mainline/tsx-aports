#!/bin/bash
# Host test for scripts/check-rules-content.sh (the content check of a built
# .apk against uc-pxx/RULES-PINS) and its call in scripts/build.sh.
set -u
HERE=$(cd "$(dirname "$0")/../.." && pwd)
S=$HERE/scripts/check-rules-content.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
N=0 F=0
ok()  { N=$((N + 1)); echo "  ok: $*"; }
bad() { F=$((F + 1)); echo "  FAIL: $*"; }
printf 'bootctl\n' > "$T/bootctl"; printf 'other\n' > "$T/other"; printf 'board\n' > "$T/board"
B=$(sha256sum "$T/bootctl" | cut -d' ' -f1)
BS=$(sha256sum "$T/board" | cut -d' ' -f1)
# a boot image: header with kernel_size and page 2048, a 2 MiB shim, the "Linux Image"
python3 -I - "$T/img" <<'PY'
import struct, sys
page, shim, linux = 2048, b"\0" * 0x200000, b"LINUX IMAGE"
h = bytearray(page); h[0:8] = b"ANDROID!"; struct.pack_into("<I", h, 8, len(shim) + len(linux)); struct.pack_into("<I", h, 36, page)
open(sys.argv[1], "wb").write(bytes(h) + shim + linux)
PY
L=$(printf 'LINUX IMAGE' | sha256sum | cut -d' ' -f1)
printf '%s usr/sbin/uc-pxx-bootctl # test\n%s linux-image:boot/uc-pxx-lts.img # test\n%s usr/local/lib/tsx/board.sh # test\n' "$B" "$L" "$BS" > "$T/list"
export TSX_RULES_PINS=$T/list
# mk CMD...: a package $T/p.apk with a .PKGINFO and what CMD puts into $T/r
mk() { rm -rf "$T/r"; mkdir -p "$T/r"; printf 'pkgname = test\n' > "$T/r/.PKGINFO"; "$@"; tar -czf "$T/p.apk" -C "$T/r" .; }
put() { mkdir -p "$T/r/$(dirname "$2")"; cp "$1" "$T/r/$2"; }
mk put "$T/bootctl" usr/sbin/uc-pxx-bootctl
sh "$S" "$T/p.apk" >/dev/null 2>&1 && ok "a listed bootctl passes" || bad "a listed bootctl refused"
mk put "$T/other" usr/sbin/uc-pxx-bootctl
sh "$S" "$T/p.apk" >/dev/null 2>&1 && bad "an unlisted bootctl passed" || ok "an unlisted bootctl refused (whatever the recipe declares)"
TSX_ALLOW_UNREVIEWED_PINS=1 sh "$S" "$T/p.apk" 2>&1 | grep -q WARNING && ok "the override warns" || bad "no warning with the override"
mk put "$T/other" usr/sbin/uc-pxx-arm-slot
sh "$S" "$T/p.apk" >/dev/null 2>&1 && bad "an unlisted arm-slot passed" || ok "an unlisted arm-slot refused"
mk put "$T/other" usr/local/sbin/uc-pxx-led
sh "$S" "$T/p.apk" >/dev/null 2>&1 && ok "a package without guarded files passes" || bad "an unguarded package refused"
mk put "$T/img" boot/uc-pxx-lts.img
sh "$S" "$T/p.apk" >/dev/null 2>&1 && ok "a listed kernel Image passes" || bad "a listed kernel Image refused"
cp "$T/img" "$T/img0"
python3 -I -c 'import sys; d = bytearray(open(sys.argv[1], "rb").read()); d[2048 + 0x200000] ^= 1; open(sys.argv[1], "wb").write(d)' "$T/img"; mk put "$T/img" boot/uc-pxx-lts.img
sh "$S" "$T/p.apk" >/dev/null 2>&1 && bad "an unlisted kernel Image passed" || ok "an unlisted kernel Image refused"
sh "$S" --category xx60 "$T/p.apk" >/dev/null 2>&1 && bad "an unlisted kernel Image passed with --category xx60" || ok "an unlisted kernel Image refused in category xx60 too"
# the stable flavor: its own linux-image line, an LTS line does not cover it
python3 -I -c 'import sys; d = bytearray(open(sys.argv[1], "rb").read()); d[2048 + 0x200000] ^= 1; open(sys.argv[1], "wb").write(d)' "$T/img"; mk put "$T/img" boot/uc-pxx-stable.img
sh "$S" "$T/p.apk" >/dev/null 2>&1 && bad "a stable Image with only an LTS line passed" || ok "a stable Image needs its own line (an LTS line does not cover it)"
printf '%s linux-image:boot/uc-pxx-stable.img # test\n' "$L" >> "$T/list"
sh "$S" "$T/p.apk" >/dev/null 2>&1 && ok "a listed stable kernel Image passes" || bad "a listed stable kernel Image refused"
mk sh -c "mkdir -p $T/r/boot; ln -s uc-pxx-lts.img $T/r/boot/uc-pxx-stable.img"
sh "$S" "$T/p.apk" >/dev/null 2>&1 && bad "a link at the stable image path passed" || ok "a link at the stable image path refused"
mk sh -c "mkdir -p $T/r/boot; ln -s uc-pxx-stable.img $T/r/boot/uc-pxx-lts.img"
sh "$S" "$T/p.apk" >/dev/null 2>&1 && bad "a link at the LTS image path passed" || ok "a link at the LTS image path refused"
mk put "$T/other" usr/libexec/uc-pxx-step2/uc-pxx-step2
TSX_ALLOW_UNREVIEWED_PINS=1 sh "$S" "$T/p.apk" >/dev/null 2>&1 && bad "a step-2 file in a package passed" || ok "uc-pxx-step2 is never in a package, also with the override"
sh "$S" --category xx60 "$T/p.apk" >/dev/null 2>&1 && bad "a step-2 file passed with --category xx60" || ok "uc-pxx-step2 is never in a package of category xx60 either"
mk put "$T/other" usr/sbin/uc-pxx-bootctl-inst
TSX_ALLOW_UNREVIEWED_PINS=1 sh "$S" "$T/p.apk" >/dev/null 2>&1 && bad "bootctl-inst in a package passed" || ok "uc-pxx-bootctl-inst is never in a package"
mk sh -c "mkdir -p $T/r/usr/sbin; ln -s /bin/true $T/r/usr/sbin/uc-pxx-bootctl"
sh "$S" "$T/p.apk" >/dev/null 2>&1 && bad "a link at a guarded path passed" || ok "a link at a guarded path refused"

echo "-- board.sh: guarded unless the category is xx50, xx60 or xx70 (F-1)"
mk put "$T/other" usr/local/lib/tsx/board.sh
for c in xx50 xx60 xx70; do
	sh "$S" --category $c "$T/p.apk" >/dev/null 2>&1 && ok "an unlisted board.sh passes in category $c (a UC-P10 never installs it)" || bad "an unlisted board.sh refused in category $c"
done
for c in uc-pxx common xx80 XX60 xx60/; do
	sh "$S" --category "$c" "$T/p.apk" >/dev/null 2>&1 && bad "an unlisted board.sh passed in category $c" || ok "an unlisted board.sh refused in category $c"
done
sh "$S" "$T/p.apk" >/dev/null 2>&1 && bad "an unlisted board.sh passed without --category" || ok "an unlisted board.sh refused without --category"
sh "$S" --category "" "$T/p.apk" >/dev/null 2>&1 && bad "an empty --category passed" || ok "an empty --category refused"
mk put "$T/board" usr/local/lib/tsx/board.sh
sh "$S" --category uc-pxx "$T/p.apk" >/dev/null 2>&1 && ok "a listed board.sh passes in category uc-pxx" || bad "a listed board.sh refused in category uc-pxx"
mk sh -c "mkdir -p $T/r/usr/local/lib/tsx; ln -s /bin/true $T/r/usr/local/lib/tsx/board.sh"
sh "$S" --category common "$T/p.apk" >/dev/null 2>&1 && bad "a link at board.sh passed in category common" || ok "a link at board.sh refused in category common"
mk sh -c "mkdir -p $T/r/usr/local/lib/tsx $T/r/usr/sbin; cp $T/other $T/r/usr/local/lib/tsx/board.sh; cp $T/other $T/r/usr/sbin/uc-pxx-bootctl"
sh "$S" --category xx60 "$T/p.apk" >/dev/null 2>&1 && bad "an unlisted bootctl passed in category xx60" || ok "the other guarded paths stay guarded in category xx60 (an unlisted bootctl refused)"
for p in usr/sbin/uc-pxx-data-release usr/sbin/uc-pxx-slot etc/uc-pxx-mark-boot.sh; do
	mk put "$T/other" "$p"
	sh "$S" --category xx50 "$T/p.apk" >/dev/null 2>&1 && bad "an unlisted /$p passed in category xx50" || ok "an unlisted /$p refused in category xx50"
done

echo "-- an .apk that tar cannot read, or without .PKGINFO, is refused (NIT-7)"
head -c 4096 /dev/urandom > "$T/junk.apk"
TSX_ALLOW_UNREVIEWED_PINS=1 sh "$S" "$T/junk.apk" >/dev/null 2>&1 && bad "random bytes passed" || ok "random bytes refused, also with the override"
sh "$S" "$T/junk.apk" 2>&1 | grep -q 'tar cannot read' && ok "it says tar cannot read it" || bad "no 'tar cannot read' message"
mk put "$T/other" usr/local/sbin/uc-pxx-led; tar -cf "$T/plain.apk" -C "$T/r" .
sh "$S" "$T/plain.apk" >/dev/null 2>&1 && bad "a tar without gzip passed" || ok "a tar without gzip refused"
rm -rf "$T/r"; mkdir -p "$T/r/usr/local/sbin"; cp "$T/other" "$T/r/usr/local/sbin/uc-pxx-led"; tar -czf "$T/p.apk" -C "$T/r" .
TSX_ALLOW_UNREVIEWED_PINS=1 sh "$S" "$T/p.apk" >/dev/null 2>&1 && bad "an .apk without .PKGINFO passed" || ok "an .apk without .PKGINFO refused, also with the override"
sh "$S" "$T/p.apk" 2>&1 | grep -q 'no .PKGINFO' && ok "it says no .PKGINFO" || bad "no 'no .PKGINFO' message"
rm -rf "$T/r"; mkdir -p "$T/r"; ln -s /etc/hostname "$T/r/.PKGINFO"; tar -czf "$T/p.apk" -C "$T/r" .
sh "$S" "$T/p.apk" >/dev/null 2>&1 && bad "a link as .PKGINFO passed" || ok "a link as .PKGINFO refused"
# The form of a real .apk: a control segment (.PKGINFO, a tar without its end
# blocks) and a data segment, each its own gzip stream. FILLER comes first in
# the data, so a cut inside it hides the guarded file that follows.
mkreal() {   # OUT GUARDED-SOURCE [CUT]
	python3 -I - "$1" "$2" "${3:-}" <<'PY'
import gzip, io, os, sys, tarfile
out, src, cut = sys.argv[1], sys.argv[2], sys.argv[3]
def seg(members, end):
	b = io.BytesIO()
	t = tarfile.open(fileobj=b, mode="w", format=tarfile.PAX_FORMAT)
	for name, data in members:
		ti = tarfile.TarInfo(name); ti.size = len(data); t.addfile(ti, io.BytesIO(data))
	off = t.offset
	t.close()
	return b.getvalue() if end else b.getvalue()[:off]
ctl = seg([(".PKGINFO", b"pkgname = test\n")], False)
data = seg([("usr/share/filler", os.urandom(262144)), ("usr/sbin/uc-pxx-bootctl", open(src, "rb").read())], True)
blob = gzip.compress(ctl) + gzip.compress(data)
if cut:
	blob = blob[:len(gzip.compress(ctl)) + 65536]
open(out, "wb").write(blob)
PY
}
mkreal "$T/real.apk" "$T/bootctl"
sh "$S" "$T/real.apk" >/dev/null 2>&1 && ok "a two-segment .apk with a listed bootctl passes" || bad "a two-segment .apk with a listed bootctl refused"
mkreal "$T/real.apk" "$T/other"
sh "$S" "$T/real.apk" >/dev/null 2>&1 && bad "the data segment of a two-segment .apk was not read" || ok "the data segment of a two-segment .apk is read (an unlisted bootctl refused)"
mkreal "$T/cut.apk" "$T/other" cut
TSX_ALLOW_UNREVIEWED_PINS=1 sh "$S" "$T/cut.apk" >/dev/null 2>&1 && bad "a cut .apk passed" || ok "a cut .apk (the guarded file not reached) refused, also with the override"

echo "-- scripts/build.sh: both checks with bash (F-7), every .apk of the build (subpackages)"
# cb ARGS...: check_built_apks of scripts/build.sh, in a subshell (build.sh sets -e)
# (build.sh sets HERE and REPO from $0: REPO is set again from ROOT)
ROOT=$HERE
cb() { ( TSX_APORTS_BUILD_SH_SOURCE_ONLY=1 . "$ROOT/scripts/build.sh"; REPO=$ROOT; check_built_apks "$@" ) >"$T/cb.out" 2>&1; }
D=$T/pk/uc-pxx/aarch64; mkdir -p "$D"
mk put "$T/bootctl" usr/sbin/uc-pxx-bootctl; cp "$T/p.apk" "$D/old-1-r0.apk"
mk put "$T/other" usr/sbin/uc-pxx-bootctl; cp "$T/p.apk" "$D/stale-1-r0.apk"
touch -d '2 hours ago' "$D/old-1-r0.apk" "$D/stale-1-r0.apk"
touch -d '1 hour ago' "$T/mark"
mk put "$T/other" usr/local/sbin/uc-pxx-led; cp "$T/p.apk" "$D/pkg-1-r0.apk"
mk put "$T/other" usr/sbin/uc-pxx-bootctl; cp "$T/p.apk" "$D/pkg-sub-1-r0.apk"
cb "$D" uc-pxx "$T/mark" 1-r0 pkg pkg-sub && bad "a subpackage with an unlisted bootctl passed" || ok "a subpackage with an unlisted bootctl refused"
[ ! -e "$D/pkg-sub-1-r0.apk" ] && [ -e "$D/pkg-1-r0.apk" ] && ok "the refused subpackage is removed, the package stays" || bad "removal: not the refused subpackage only"
[ -e "$D/stale-1-r0.apk" ] && ok "an .apk older than the build is not checked" || bad "an older .apk was checked"
mk put "$T/other" usr/sbin/uc-pxx-bootctl; cp "$T/p.apk" "$D/odd-name-1-r0.apk"
cb "$D" uc-pxx "$T/mark" 1-r0 pkg && bad "an .apk of the build with another name passed" || ok "an .apk of the build with a name the recipe does not give is checked (refused)"
[ ! -e "$D/odd-name-1-r0.apk" ] && ok "and removed" || bad "the odd-named .apk was not removed"
cb "$D" uc-pxx "$T/mark" 1-r0 pkg && ok "the clean package passes" || bad "the clean package refused"
cb "$D" uc-pxx "$T/mark" 1-r0 nopkg && bad "a missing package passed" || ok "a missing package .apk fails the build"
D=$T/pk/xx60/armv7; mkdir -p "$D"
mk put "$T/other" usr/local/lib/tsx/board.sh; cp "$T/p.apk" "$D/b-1-r0.apk"; cp "$T/p.apk" "$D/b-kiosk-1-r0.apk"
cb "$D" xx60 "$T/mark" 1-r0 b b-kiosk && ok "an xx60 package and subpackage with their own board.sh pass" || bad "an xx60 board.sh package refused"
D=$T/pk/common/aarch64; mkdir -p "$D"; cp "$T/p.apk" "$D/b-1-r0.apk"
cb "$D" common "$T/mark" 1-r0 b && bad "a common package with an unlisted board.sh passed" || ok "a common package with an unlisted board.sh refused"
echo "-- an .apk that the build wrote outside DIR, a link, a file that cannot be removed (review MINOR-1, NIT-2)"
R2=$T/repo2; P2=$R2/packages/v3.24
mkdir -p "$R2/scripts" "$P2/common/aarch64" "$P2/common/armv7" "$P2/xx60/armv7"; cp "$S" "$R2/scripts/"
cbr() { ( TSX_APORTS_BUILD_SH_SOURCE_ONLY=1 . "$ROOT/scripts/build.sh"; REPO=$R2; check_built_apks "$@" ) >"$T/cb.out" 2>&1; }
mk put "$T/other" usr/local/sbin/uc-pxx-led; cp "$T/p.apk" "$P2/common/aarch64/x-1-r0.apk"
mk put "$T/other" usr/local/lib/tsx/board.sh; cp "$T/p.apk" "$P2/common/armv7/x-evil-1-r0.apk"
cbr "$P2/common/aarch64" common "$T/mark" 1-r0 x && bad "a subpackage with its own arch (common/armv7) passed unchecked" || ok "a subpackage with its own arch is checked in its folder (an unlisted board.sh in common/armv7 refused)"
grep -q 'NOT IN THE RULES: /usr/local/lib/tsx/board.sh' "$T/cb.out" && [ ! -e "$P2/common/armv7/x-evil-1-r0.apk" ] && ok "  ... by its content, and removed" || bad "  ... not refused by content or not removed"
cp "$T/p.apk" "$P2/xx60/armv7/x-b-1-r0.apk"
cbr "$P2/common/aarch64" common "$T/mark" 1-r0 x && ok "an .apk of the build in xx60/armv7 is checked with the category xx60 (its own board.sh passes)" || bad "an .apk in xx60/armv7 refused"
grep -q 'category xx60' "$T/cb.out" && ok "  ... with --category xx60" || bad "  ... not with --category xx60"
rm -f "$P2/xx60/armv7/x-b-1-r0.apk"
ln -s x-1-r0.apk "$P2/common/aarch64/x-link-1-r0.apk"
cbr "$P2/common/aarch64" common "$T/mark" 1-r0 x && bad "a link .apk passed" || ok "a link .apk of the build is refused"
[ ! -L "$P2/common/aarch64/x-link-1-r0.apk" ] && [ -f "$P2/common/aarch64/x-1-r0.apk" ] && ok "  ... the link is removed, its target stays" || bad "  ... link removal"
cp "$T/p.apk" "$P2/common/armv7/x-evil-1-r0.apk"; chmod 555 "$P2/common/armv7"
cbr "$P2/common/aarch64" common "$T/mark" 1-r0 x; r=$?; chmod 755 "$P2/common/armv7"
if [ -e "$P2/common/armv7/x-evil-1-r0.apk" ]; then
	[ $r != 0 ] && grep -q 'could not remove' "$T/cb.out" && ! grep -q 'build.sh: removed' "$T/cb.out" && ok "a refused .apk that cannot be removed: 'could not remove', the run fails" || bad "no truthful message for a file that cannot be removed"
else
	echo "  (the folder could be written as read-only here, for example as root: the could-not-remove case is not run)"
fi
subs=$( (TSX_APORTS_BUILD_SH_SOURCE_ONLY=1 . "$ROOT/scripts/build.sh"; REPO=$ROOT; apkbuild_subpackages xx60/tsx-xx60-board) | tr '\n' ' ')
[ "$subs" = "tsx-xx60-board-kiosk tsx-xx60-board-ha " ] && ok "apkbuild_subpackages reads the subpackages of tsx-xx60-board" || bad "apkbuild_subpackages: '$subs'"
unset TSX_RULES_PINS
grep -qF 'bash "$REPO/scripts/check-rules-pins.sh" "$REPO/$PKGDIR/APKBUILD" || exit 1' "$HERE/scripts/build.sh" && ok "build.sh runs check-rules-pins.sh with bash before abuild" || bad "build.sh: no bash call of check-rules-pins.sh"
grep -qF 'if [ -L "$f" ] || ! bash "$REPO/scripts/check-rules-content.sh" ${c:+--category "$c"} "$f" </dev/null; then' "$HERE/scripts/build.sh" && ok "build.sh runs check-rules-content.sh with bash and the category of the folder, and refuses a link" || bad "build.sh: no bash call of check-rules-content.sh"
grep -qF 'check_built_apks "$REPO/packages/v3.24/${PKGDIR%%/*}/$PKGARCH" "${PKGDIR%%/*}" "$MARK" "$PKGVER-r$PKGREL" \' "$HERE/scripts/build.sh" && grep -qF '"$PKGNAME" $(apkbuild_subpackages "$PKGDIR") || { rm -f "$MARK"; exit 1; }' "$HERE/scripts/build.sh" \
	&& ok "build.sh checks every built .apk (package and subpackages) after abuild" || bad "build.sh: no check_built_apks call"
grep -qE '(^|[^a-z])sh "\$REPO/scripts/check-rules-' "$HERE/scripts/build.sh" && bad "build.sh still runs a check with sh" || ok "build.sh runs no check with sh"
echo "$N ok, $F failed"
[ "$F" = 0 ]
