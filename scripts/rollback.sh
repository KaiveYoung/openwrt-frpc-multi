#!/bin/sh

set -eu
umask 077
test "$#" = 0
record=$(dirname "$0")
case "$record" in /root/frpc-multi-backups/full-*) ;; *) exit 2 ;; esac
exec 9>/var/lock/frpc-multi.lock
flock -x 9
printf '%s\n' 'Persistent /etc/config/frpc-multi is preserved, not checked or restored.'
test -f "$record/installed-files"
if test ! -s "$record/installed-files"; then
	printf '%s\n' 'No replacements recorded; nothing to restore.'
	exit 0
fi
test -f "$record/prepared"

refuse() {
	printf '%s\n' 'Rollback refused: incomplete record or changed code/backup; no further files restored.' >&2
	exit 1
}
matches() {
	test -f "$1" && test ! -L "$1" || return 1
	digest=$(sha256sum "$1") || return 1
	digest=${digest%% *}
	grep -Fxq "$digest  $2" "$3"
}
# Classify only journaled intentions, never every path in the payload list.
# An unchanged original means the rename never happened (or was restored).
classify() {
	path=$1
	case "$path" in
		etc/config/frpc-multi) printf '%s\n' keep; return ;;
		etc/init.d/frpc-multi|usr/sbin/frpc-multi|usr/sbin/frpc-multi-check|usr/lib/lua/frpc_multi/*.lua|usr/libexec/rpcd/frpc-multi|usr/share/luci/menu.d/*frpc-multi.json|usr/share/rpcd/acl.d/*frpc-multi.json|www/luci-static/resources/view/frpc-multi.js) ;;
		*) return 1 ;;
	esac
	case "$path" in *..*|*[!a-zA-Z0-9_./-]*) return 1 ;; esac
	grep -Fxq "$path" "$record/files" || return 1
	if grep -Fxq "$path" "$record/previous-files"; then
		matches "$record/previous/$path" "$path" "$record/previous.sha256" || return 1
		if cmp -s "/$path" "$record/previous/$path" && test ! -L "/$path"; then printf '%s\n' keep; return; fi
	elif test ! -e "/$path" && test ! -L "/$path"; then
		printf '%s\n' keep; return
	fi
	matches "/$path" "$path" "$record/installed.sha256" || return 1
	if grep -Fxq "$path" "$record/previous-files"; then printf '%s\n' restore; else printf '%s\n' remove; fi
}

pending=$(mktemp "$record/rollback-pending.XXXXXX")
cleanup() {
	while read -r action temporary path; do
		if test "$action" = restore; then rm -f "$temporary"; fi
	done <"$pending"
	rm -f "$pending"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
while IFS= read -r path; do
	action=$(classify "$path") || refuse
	case "$action" in
		restore)
			temporary=$(mktemp "/$(dirname "$path")/.frpc-multi-restore.XXXXXX")
			if ! printf '%s %s %s\n' "$action" "$temporary" "$path" >>"$pending"; then rm -f "$temporary"; exit 1; fi
			cp -p "$record/previous/$path" "$temporary"
			cmp "$record/previous/$path" "$temporary"
			;;
		remove) printf '%s - %s\n' "$action" "$path" >>"$pending" ;;
	esac
done <"$record/installed-files"

# No deployed code is loaded here. Delete only our procd service and wait for
# its instances to disappear, while apply/actions remain excluded by FD9.
lua - <<'LUA'
local connection = assert(require('ubus').connect())
local nixio = require('nixio')
local function call(method, name)
    local ok, result, code = pcall(connection.call, connection, 'service', method, {name = name})
    assert(ok and (code == nil or code == 0), 'Service operation failed')
    return result
end
local function empty(name)
    local result = call('list', name)
    assert(type(result) == 'table', 'Service list unavailable')
    local service = result[name]
    return not service or not service.instances or next(service.instances) == nil
end
for _, name in ipairs({'frpc-multi', 'frpc-multi-observer'}) do
 if not empty(name) then
    call('delete', name) -- Successful libubus calls may return nil,nil.
    local stopped = false
    for _ = 1, 100 do
        if empty(name) then stopped = true; break end
        nixio.nanosleep(0, 100000000)
    end
    assert(stopped, 'Service instances still present')
 end
end
connection:close()
LUA
# Recheck after preparation/stop, still under the same lock.
while IFS= read -r path; do classify "$path" >/dev/null || refuse; done <"$record/installed-files"
while read -r action temporary path; do
	case "$action" in
		restore) mv -f "$temporary" "/$path" ;;
		remove) rm -f "/$path" ;;
	esac
done <"$pending"
# Do not invoke a possibly broken installed init script even for disable.
for link in /etc/rc.d/[SK][0-9][0-9]frpc-multi; do
	test -L "$link" || continue
	case "$(readlink "$link")" in ../init.d/frpc-multi|/etc/init.d/frpc-multi) rm "$link" ;; esac
done
flock -u 9
exec 9>&-
if test -x /etc/init.d/frpc-multi; then
	if test "$(cat "$record/service-state")" = enabled; then /etc/init.d/frpc-multi enable; fi
	/etc/init.d/frpc-multi reload
fi
/etc/init.d/rpcd reload
if test -f /tmp/luci-indexcache; then rm /tmp/luci-indexcache; fi
printf '%s\n' 'Deployment files restored. Backup record retained.'
