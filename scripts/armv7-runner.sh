#!/bin/sh
# Check that this CI host runs armv7 containers. Most arm64 runner hosts do
# this natively. Some hosts have no AArch32 and fail with "exec format error".
#   scripts/armv7-runner.sh probe    run one armv7 container, write native=true or
#                               native=false to $GITHUB_OUTPUT
#   scripts/armv7-runner.sh verify   run it again after qemu is registered, exit 1
#                               when it still fails
# The workflow registers qemu (docker/setup-qemu-action) between the two
# commands, only when the probe says native=false.
# Env: ALPINE_IMAGE (default alpine:3.24, the image of the build scripts),
# TSX_ARMV7_FORCE_QEMU=1 (ignore the result of the probe, to test the qemu path).
set -u
IMAGE=${ALPINE_IMAGE:-alpine:3.24}

run_armv7() {
	docker run --rm --platform linux/arm/v7 "$IMAGE" apk --print-arch 2>&1
}

case "${1:-}" in
probe)
	echo "host: $(uname -m), $(lscpu 2>/dev/null | sed -n -e 's/^Model name: *//p' -e 's/^CPU op-mode(s): *//p' | tr '\n' ',')"
	grep -m1 -i 'CPU part' /proc/cpuinfo || true
	if [ -e /proc/sys/fs/binfmt_misc/qemu-arm ]; then echo "qemu-arm is registered"; else echo "qemu-arm is not registered"; fi
	out=$(run_armv7)
	arch=$(printf '%s\n' "$out" | tail -n1)
	native=false
	if [ "$arch" = armv7 ]; then
		native=true
		echo "armv7 container: runs natively (apk --print-arch = $arch)"
	else
		echo "armv7 container: failed (apk --print-arch gave: $out)"
	fi
	if [ "${TSX_ARMV7_FORCE_QEMU:-}" = 1 ]; then
		echo "TSX_ARMV7_FORCE_QEMU=1: use qemu"
		native=false
	fi
	echo "native=$native"
	[ -z "${GITHUB_OUTPUT:-}" ] || echo "native=$native" >> "$GITHUB_OUTPUT"
	;;
verify)
	out=$(run_armv7)
	arch=$(printf '%s\n' "$out" | tail -n1)
	if [ "$arch" != armv7 ]; then
		echo "ERROR: the armv7 container does not run with qemu either (apk --print-arch gave: $out)" >&2
		echo "ERROR: run the job again." >&2
		exit 1
	fi
	if [ -e /proc/sys/fs/binfmt_misc/qemu-arm ]; then
		echo "armv7 container: runs with qemu (apk --print-arch = $arch)"
	else
		echo "armv7 container: runs, but qemu-arm is not registered (apk --print-arch = $arch)"
	fi
	;;
*)
	echo "usage: $0 probe|verify" >&2
	exit 2
	;;
esac
