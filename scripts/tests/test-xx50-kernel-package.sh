#!/bin/bash
# Host test of the package tsx-xx50-kernel-lts (xx50/tsx-xx50-kernel-lts):
#   1. package() on a made-up bundle puts one uImage for each board in
#      /boot (uImage-lts-tss752, uImage-lts-tsw1050) and both DTBs
#   2. the install and upgrade hooks (they are the same file) choose the
#      uImage of the board by the first compatible string, write nothing on
#      another board, with no card, or on a card of the boot ROM, and call
#      tsx-kernel-slots with the uInitrd and the rescue image
# It needs tar, gzip and sha256sum. No network, no root, no device.
set -uo pipefail
REPO=$(cd "$(dirname "$0")/../.." && pwd)
D=$REPO/xx50/tsx-xx50-kernel-lts
N=0 F=0
ok() { echo "  ok: $*"; N=$((N + 1)); }
bad() { echo "  FAIL: $*"; F=$((F + 1)); }
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT

echo "== package() with a made-up bundle"
REL=$(sed -n 's/^_kernelrelease=//p' "$D/APKBUILD")
S=$W/src; P=$W/pkg; mkdir -p "$S" "$P" "$W/mods/lib/modules/$REL"
for f in uImage-tss752 uImage-tsw1050 uInitrd tsx-xx50-rescue.img imx53-crestron-tss752.dtb imx53-crestron-tsw1050.dtb; do echo "$f" > "$S/$f"; done
echo "$REL" > "$S/kernel.release"; echo "abc test" > "$S/kernel.commit"; echo x > "$W/mods/lib/modules/$REL/modules.dep"
tar -C "$W/mods" -czf "$S/modules-$REL.tar.gz" lib
(cd "$S" && sha256sum uImage-tss752 uImage-tsw1050 uInitrd tsx-xx50-rescue.img imx53-crestron-tss752.dtb imx53-crestron-tsw1050.dtb "modules-$REL.tar.gz" > CHECKSUMS.sha256)
if (cd "$W" && chown() { :; }; srcdir=$S pkgdir=$P; . "$D/APKBUILD"; package) > "$W/pkg.out" 2>&1; then ok "package() ends with 0"; else bad "package(): $(cat "$W/pkg.out")"; fi
for f in boot/uImage-lts-tss752 boot/uImage-lts-tsw1050 boot/uInitrd-lts boot/tsx-xx50-rescue-lts.img boot/imx53-crestron-tss752-lts.dtb boot/imx53-crestron-tsw1050-lts.dtb usr/share/tsx/kernel-lts.release; do
	[ -s "$P/$f" ] && ok "the package has /$f" || bad "the package has no /$f"
done
[ "$(cat "$P/boot/uImage-lts-tsw1050")" = uImage-tsw1050 ] && [ "$(cat "$P/boot/uImage-lts-tss752")" = uImage-tss752 ] && ok "each uImage is the file of its board" || bad "the uImage files are mixed"
[ ! -e "$P/boot/uImage-lts" ] && ok "no uImage-lts without a board name" || bad "uImage-lts is in the package"
grep -q 'depends="tsx-xx50-board>=0.3.11"' "$D/APKBUILD" && ok "depends on the board package with the model check" || bad "depends"
cmp -s "$D/tsx-xx50-kernel-lts.post-install" "$D/tsx-xx50-kernel-lts.post-upgrade" && ok "post-install and post-upgrade are the same file" || bad "the hooks differ"
sh -n "$D/tsx-xx50-kernel-lts.post-install" && ok "the hook passes sh -n" || bad "sh -n"

echo "== the hook"
# hook COMPAT CARD FLAG: run a copy of the hook with made-up paths. COMPAT
# is the content of the compatible file ("-" for no file), CARD is yes or
# no, FLAG is yes or no (the file /etc/tsx/no-uboot-env). The log has the
# calls of tsx-kernel-slots.
hook() {
	rm -f "$W/log" "$W/compat" "$W/card" "$W/flag"
	[ "$1" = - ] || printf "$1" > "$W/compat"
	[ "$2" = yes ] && : > "$W/card"
	[ "$3" = yes ] && : > "$W/flag"
	printf '#!/bin/sh\necho "slots $*" >> %s/log\nexit ${SLOTS_EXIT:-0}\n' "$W" > "$W/slots"; chmod +x "$W/slots"
	sed -e "s#/proc/device-tree/compatible#$W/compat#" -e "s#\[ -b /dev/mmcblk0 \]#[ -e $W/card ]#" \
	    -e "s#/etc/tsx/no-uboot-env#$W/flag#" -e "s#/usr/local/sbin/tsx-kernel-slots#$W/slots#g" \
	    "$D/tsx-xx50-kernel-lts.post-install" > "$W/hook.sh"
	sh "$W/hook.sh" > "$W/hook.out" 2>&1
	HRC=$?
}
hook 'crestron,tss752\0fsl,imx53\0' yes no
[ "$HRC" = 0 ] && [ "$(cat "$W/log")" = "slots write /boot/uImage-lts-tss752 /boot/uInitrd-lts
slots rescue /boot/tsx-xx50-rescue-lts.img" ] && ok "a TSS-752 gets uImage-lts-tss752" || bad "TSS-752: $(cat "$W/log" "$W/hook.out")"
grep -q "reboot to start the new kernel" "$W/hook.out" && ok "the hook asks for a reboot" || bad "no reboot line"
hook 'crestron,tsw1050\0fsl,imx53\0' yes no
[ "$HRC" = 0 ] && [ "$(head -n 1 "$W/log")" = "slots write /boot/uImage-lts-tsw1050 /boot/uInitrd-lts" ] && ok "a TSW-1050 gets uImage-lts-tsw1050" || bad "TSW-1050: $(cat "$W/log" "$W/hook.out")"
hook 'crestron,tsw1050\0fsl,imx53\0' yes yes
[ "$HRC" = 0 ] && [ ! -e "$W/log" ] && ok "a card of the boot ROM (no-uboot-env): nothing written" || bad "no-uboot-env: $(cat "$W/log")"
hook 'crestron,tss752\0fsl,imx53\0' no no
[ "$HRC" = 0 ] && [ ! -e "$W/log" ] && ok "no mmcblk0 (a container, an image build): nothing written" || bad "no card: $(cat "$W/log")"
hook 'fsl,imx53-qsb\0fsl,imx53\0' yes no
[ "$HRC" = 0 ] && [ ! -e "$W/log" ] && ok "another board: nothing written" || bad "another board: $(cat "$W/log")"
hook 'fsl,imx53\0crestron,tss752\0' yes no
[ "$HRC" = 0 ] && [ ! -e "$W/log" ] && ok "the Crestron string is not the first one: nothing written" || bad "second string: $(cat "$W/log")"
hook - yes no
[ "$HRC" = 0 ] && [ ! -e "$W/log" ] && ok "no compatible file: nothing written" || bad "no compatible: $(cat "$W/log")"
SLOTS_EXIT=1 hook 'crestron,tsw1050\0fsl,imx53\0' yes no
[ "$HRC" = 0 ] && grep -q "ERROR: the kernel slots are not written" "$W/hook.out" && grep -q "tsx-kernel-slots write /boot/uImage-lts-tsw1050 /boot/uInitrd-lts" "$W/hook.out" && ok "a failed write: the hook ends with 0 and names the command of the board" || bad "failed write: $(cat "$W/hook.out")"

echo "== $N ok, $F failed"
[ $F = 0 ] && echo PASS test-xx50-kernel-package || echo FAIL test-xx50-kernel-package
exit $F
