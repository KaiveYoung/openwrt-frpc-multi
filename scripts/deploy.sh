#!/bin/sh

set -eu
umask 077
usage() {
	printf '%s\n' \
		'Usage: scripts/deploy.sh [user@]host' \
		'Run from the project root. Supply exactly one SSH target (DNS name or IPv4).' \
		'Target characters: ASCII letters, digits, _, ., -, and one optional @.' \
		'Options, whitespace, SSH URLs, and IPv6 literals are not accepted.' \
		'SSH uses normal known_hosts, BatchMode=yes, and StrictHostKeyChecking=yes.' \
		'FRPC_MULTI_KNOWN_HOSTS: optional readable regular file with an absolute path;' \
		'  path characters must be ASCII letters, digits, _, ., /, or -.' \
		'TMPDIR: absolute staging directory (default: $HOME/.cache/openwrt-frpc-multi).' \
		'FRPC_MULTI_DEFER_APPLY: 0 (default) or 1 to defer service application.'
}
if [ "$#" -eq 1 ] && { [ "$1" = '--help' ] || [ "$1" = '-h' ]; }; then
	usage
	exit 0
fi
if [ "$#" -ne 1 ]; then
	usage >&2
	exit 2
fi
target=$1
case "$target" in
	''|-*|@*|*@|*@-*|*@*@*|*[!a-zA-Z0-9_.@-]*)
		printf '%s\n' 'Invalid SSH target; expected a single [user@]host, not options or a command.' >&2
		exit 2 ;;
esac
set -- -o BatchMode=yes -o StrictHostKeyChecking=yes -o ConnectTimeout=10
if [ "${FRPC_MULTI_KNOWN_HOSTS+x}" = x ]; then
	case "$FRPC_MULTI_KNOWN_HOSTS" in
		''|*[!a-zA-Z0-9_./-]*) printf '%s\n' 'Invalid FRPC_MULTI_KNOWN_HOSTS path.' >&2; exit 2 ;;
	esac
	case "$FRPC_MULTI_KNOWN_HOSTS" in
		/*) ;;
		*) printf '%s\n' 'FRPC_MULTI_KNOWN_HOSTS must be an absolute path.' >&2; exit 2 ;;
	esac
	if [ ! -f "$FRPC_MULTI_KNOWN_HOSTS" ] || [ ! -r "$FRPC_MULTI_KNOWN_HOSTS" ]; then
		printf '%s\n' 'FRPC_MULTI_KNOWN_HOSTS must be a readable regular file.' >&2
		exit 2
	fi
	set -- "$@" -o "UserKnownHostsFile=$FRPC_MULTI_KNOWN_HOSTS"
fi
test -d package/luci-app-frpc-multi/htdocs
defer=${FRPC_MULTI_DEFER_APPLY:-0}
case "$defer" in 0|1) ;; *) exit 2 ;; esac

TMPDIR=${TMPDIR-${HOME:?HOME is required when TMPDIR is unset}/.cache/openwrt-frpc-multi}
case "$TMPDIR" in
	/*) ;;
	*) printf '%s\n' 'TMPDIR must be a nonempty absolute directory path.' >&2; exit 2 ;;
esac
export TMPDIR
export TMP="$TMPDIR" TEMP="$TMPDIR"
mkdir -p "$TMPDIR"
build=$(mktemp -d "$TMPDIR/frpc-multi-deploy.XXXXXX")
trap 'rm -rf "$build"' EXIT
trap 'exit 1' HUP INT TERM
mkdir "$build/payload"
printf '%s\n' "$defer" >"$build/defer-apply"
cp -R package/frpc-multi/files/. "$build/payload/"
cp -R package/luci-app-frpc-multi/root/. "$build/payload/"
mkdir "$build/payload/www"
cp -R package/luci-app-frpc-multi/htdocs/. "$build/payload/www/"
find "$build/payload" -type f | LC_ALL=C sort | while IFS= read -r path; do
	printf '%s\n' "${path#"$build/payload/"}"
done >"$build/files"
tar -C "$build" -cf - payload files defer-apply -C "$PWD" scripts/install-device.sh scripts/rollback.sh |
	ssh "$@" "$target" '
set -eu
umask 077
stage=$(mktemp -d /var/run/frpc-multi-deploy.XXXXXX)
trap '\''rm -rf "$stage"'\'' EXIT
trap '\''exit 1'\'' HUP INT TERM
tar -xf - -C "$stage"
sh "$stage/scripts/install-device.sh" "$stage"
'
