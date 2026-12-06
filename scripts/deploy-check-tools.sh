#!/bin/sh

# First installation only. Existing files are never overwritten.
set -eu
umask 077

usage() {
	printf '%s\n' \
		'Usage: scripts/deploy-check-tools.sh [user@]host' \
		'First installation only; existing target files are never overwritten.' \
		'Run from the project root. Supply exactly one SSH target (DNS name or IPv4).' \
		'Target characters: ASCII letters, digits, _, ., -, and one optional @.' \
		'Options, whitespace, SSH URLs, and IPv6 literals are not accepted.' \
		'SSH uses normal known_hosts, BatchMode=yes, and StrictHostKeyChecking=yes.' \
		'FRPC_MULTI_KNOWN_HOSTS: optional readable regular file with an absolute path;' \
		'  path characters must be ASCII letters, digits, _, ., /, or -.'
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
if [ ! -f package/frpc-multi/Makefile ]; then
	printf '%s\n' 'Run from the project root.' >&2
	exit 2
fi

tar -C package/frpc-multi/files -cf - etc/config/frpc-multi usr/sbin/frpc-multi-check \
	usr/lib/lua/frpc_multi/config.lua usr/lib/lua/frpc_multi/check.lua \
	-C "$PWD" scripts/rollback-check-tools.sh |
	ssh "$@" "$target" '
set -eu
umask 077
test "$(/usr/bin/frpc --version)" = "0.66.0"
/usr/bin/lua -e '\''assert(require("uci").cursor)'\''
ls -d /root /etc/config /usr/sbin /usr/lib/lua /var/run >/dev/null
for path in /etc/config/frpc-multi /usr/sbin/frpc-multi-check /usr/lib/lua/frpc_multi; do
    if test -e "$path" || test -L "$path"; then
        printf "Refusing to overwrite existing target: %s\n" "$path" >&2
        exit 1
    fi
done
stage=$(mktemp -d /var/run/frpc-multi-deploy.XXXXXX)
trap '\''rm -rf "$stage"'\'' EXIT
trap '\''exit 1'\'' HUP INT TERM
tar -xf - -C "$stage"
for path in etc/config/frpc-multi usr/sbin/frpc-multi-check usr/lib/lua/frpc_multi/config.lua usr/lib/lua/frpc_multi/check.lua scripts/rollback-check-tools.sh; do
    test -f "$stage/$path"
    test ! -L "$stage/$path"
done
sh -n "$stage/usr/sbin/frpc-multi-check"
sh -n "$stage/scripts/rollback-check-tools.sh"
LUA_SOURCE="$stage/usr/lib/lua/frpc_multi" /usr/bin/lua -e '\''local p=os.getenv("LUA_SOURCE"); assert(loadfile(p.."/config.lua")); assert(loadfile(p.."/check.lua"))'\''

if test -L /root/frpc-multi-backups; then
    printf "%s\n" "Refusing symlink backup directory." >&2
    exit 1
fi
if test ! -d /root/frpc-multi-backups; then
    mkdir -m 700 /root/frpc-multi-backups
fi
record=$(mktemp -d /root/frpc-multi-backups/$(date -u +%Y%m%dT%H%M%SZ).XXXXXX)
cp "$stage/scripts/rollback-check-tools.sh" "$record/rollback.sh"
chmod 700 "$record/rollback.sh"
printf "Deployment record: %s\n" "$record"

chmod 600 "$stage/etc/config/frpc-multi"
chmod 755 "$stage/usr/sbin/frpc-multi-check"
chmod 644 "$stage/usr/lib/lua/frpc_multi/config.lua" "$stage/usr/lib/lua/frpc_multi/check.lua"
chown 0:0 "$stage/etc/config/frpc-multi" "$stage/usr/sbin/frpc-multi-check" \
    "$stage/usr/lib/lua/frpc_multi/config.lua" "$stage/usr/lib/lua/frpc_multi/check.lua"
mkdir -m 755 /usr/lib/lua/frpc_multi
cp -p "$stage/usr/lib/lua/frpc_multi/config.lua" /usr/lib/lua/frpc_multi/config.lua
cp -p "$stage/usr/lib/lua/frpc_multi/check.lua" /usr/lib/lua/frpc_multi/check.lua
cp -p "$stage/usr/sbin/frpc-multi-check" /usr/sbin/frpc-multi-check
cp -p "$stage/etc/config/frpc-multi" /etc/config/frpc-multi
sha256sum /etc/config/frpc-multi /usr/sbin/frpc-multi-check \
    /usr/lib/lua/frpc_multi/config.lua /usr/lib/lua/frpc_multi/check.lua >"$record/installed.sha256"
chmod 600 "$record/installed.sha256"
/usr/sbin/frpc-multi-check
printf "%s\n" "Deployed configuration tools only; no service or LuCI page installed."
'
