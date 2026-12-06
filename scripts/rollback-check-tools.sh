#!/bin/sh

# Stored with the first-install record. Never delete files edited since install.
set -eu
umask 077
if [ "$#" -ne 0 ]; then
	printf '%s\n' 'Usage: sh /root/frpc-multi-backups/<record>/rollback.sh' >&2
	exit 2
fi
record=$(dirname "$0")
case "$record" in
	/root/frpc-multi-backups/*) ;;
	*) printf '%s\n' 'Run the rollback copy stored with a deployment record.' >&2; exit 1 ;;
esac
if ! sha256sum -c "$record/installed.sha256" >/dev/null 2>&1; then
	printf '%s\n' 'Rollback refused: installed files are missing or changed; no files removed.' >&2
	exit 1
fi
rm /etc/config/frpc-multi /usr/sbin/frpc-multi-check \
	/usr/lib/lua/frpc_multi/config.lua /usr/lib/lua/frpc_multi/check.lua
rmdir /usr/lib/lua/frpc_multi 2>/dev/null || true
printf '%s\n' 'First-install files removed; original FRP files and deployment record preserved.'
