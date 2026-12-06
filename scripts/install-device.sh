#!/bin/sh

set -eu
umask 077
stage=${1:-}
case "$stage" in /var/run/frpc-multi-deploy.*) ;; *) exit 2 ;; esac
test "$#" = 1
read -r defer <"$stage/defer-apply"
case "$defer" in 0|1) ;; *) exit 2 ;; esac
test "$(/usr/bin/frpc --version)" = '0.66.0'
lua -e 'assert(require("uci").cursor); assert(require("ubus").connect); assert(require("luci.jsonc").parse); assert(require("nixio").fork)'
ls -d /root /etc/config /etc/init.d /usr/libexec/rpcd /usr/share/luci/menu.d /usr/share/rpcd/acl.d /www >/dev/null
test ! -L /root/frpc-multi-backups
if test ! -d /root/frpc-multi-backups; then mkdir -m 700 /root/frpc-multi-backups; fi
record=$(mktemp -d /root/frpc-multi-backups/full-$(date -u +%Y%m%dT%H%M%SZ).XXXXXX)
mkdir "$record/previous"
cp "$stage/scripts/rollback.sh" "$record/rollback.sh"
cp "$stage/files" "$record/files"
chmod 700 "$record/rollback.sh"
: >"$record/previous-files"
: >"$record/previous.sha256"
: >"$record/installed.sha256"
: >"$record/installed-files"
: >"$record/pending-files"
cleanup() {
	while read -r temporary path; do
		test ! -f "$temporary" || rm -f "$temporary"
	done <"$record/pending-files"
	rm -f "$record/installed-files.next"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
printf 'Deployment record: %s\n' "$record"

# Coordinate replacement with apply/actions. The open descriptor is inherited
# by this shell, but not retained by any started service.
exec 9>/var/lock/frpc-multi.lock
flock -x 9
if test -x /etc/init.d/frpc-multi && /etc/init.d/frpc-multi enabled; then
	printf '%s\n' enabled >"$record/service-state"
else
	printf '%s\n' disabled >"$record/service-state"
fi
# Validate the entire manifest before touching any destination. Reject duplicates
# and whitespace so the recovery journal has an unambiguous line format.
: >"$record/validated-files"
while IFS= read -r path; do
	case "$path" in
		etc/config/frpc-multi|etc/init.d/frpc-multi|usr/sbin/frpc-multi|usr/sbin/frpc-multi-check|usr/lib/lua/frpc_multi/*.lua|usr/libexec/rpcd/frpc-multi|usr/share/luci/menu.d/*frpc-multi.json|usr/share/rpcd/acl.d/*frpc-multi.json|www/luci-static/resources/view/frpc-multi.js) ;;
		*) printf '%s\n' 'Unexpected payload path.' >&2; exit 1 ;;
	esac
	case "$path" in *..*|*[!a-zA-Z0-9_./-]*) exit 1 ;; esac
	if grep -Fxq "$path" "$record/validated-files"; then exit 1; fi
	test -f "$stage/payload/$path"
	test ! -L "$stage/payload/$path"
	test ! -L "/$path"
	printf '%s\n' "$path" >>"$record/validated-files"
done <"$record/files"
test -s "$record/validated-files"
cmp "$record/files" "$record/validated-files"

# Back up and prepare every file before publishing the first one. Persistent
# configuration is not part of the code manifest and is never restored.
while IFS= read -r path; do
	if test "$path" = etc/config/frpc-multi && test -f "/$path"; then continue; fi
	if test -e "/$path"; then
		test -f "/$path"
		mkdir -p "$record/previous/$(dirname "$path")"
		cp -p "/$path" "$record/previous/$path"
		cmp "/$path" "$record/previous/$path"
		printf '%s\n' "$path" >>"$record/previous-files"
		(cd "$record/previous" && sha256sum "$path") >>"$record/previous.sha256"
	fi
	(umask 022; mkdir -p "/$(dirname "$path")")
	temporary=$(mktemp "/$(dirname "$path")/.frpc-multi-install.XXXXXX")
	# Journal the temporary name before copying; ENOSPC cannot damage /$path.
	if ! printf '%s %s\n' "$temporary" "$path" >>"$record/pending-files"; then rm -f "$temporary"; exit 1; fi
	cp "$stage/payload/$path" "$temporary"
	cmp "$stage/payload/$path" "$temporary"
	case "$path" in
		etc/init.d/*|usr/sbin/*|usr/libexec/rpcd/*) chmod 755 "$temporary" ;;
		etc/config/*) chmod 600 "$temporary" ;;
		*) chmod 644 "$temporary" ;;
	esac
	chown 0:0 "$temporary"
	if test "$path" != etc/config/frpc-multi; then
		digest=$(sha256sum "$temporary"); digest=${digest%% *}
		printf '%s  %s\n' "$digest" "$path" >>"$record/installed.sha256"
	fi
done <"$record/files"
# Finish the complete expected manifest before any rename.
printf '%s\n' ready >"$record/prepared"
while read -r temporary path; do
	# Record intent first: rollback accepts either the expected payload or the
	# original backup, including an interrupted/failed rename.
	# Rewrite the journal atomically too: a short append on ENOSPC must not
	# make earlier, successfully replaced files impossible to recover.
	cp "$record/installed-files" "$record/installed-files.next"
	printf '%s\n' "$path" >>"$record/installed-files.next"
	mv -f "$record/installed-files.next" "$record/installed-files"
	if test "$path" = etc/config/frpc-multi; then
		# UCI commit does not take this lock. Atomic create-only publication
		# preserves a configuration created while payloads were being staged.
		if ln "$temporary" "/$path"; then
			rm "$temporary"
		else
			test -f "/$path" && test ! -L "/$path"
		fi
	else
		mv -f "$temporary" "/$path"
	fi
done <"$record/pending-files"
flock -u 9
exec 9>&-

/etc/init.d/frpc-multi enable
if test "$defer" = 0; then
	/etc/init.d/frpc-multi reload
else
	printf '%s\n' 'Process migration deferred; existing instances are not restarted.'
fi
# HUP reloads rpcd plugins and ACLs without changing network or SSH settings.
/etc/init.d/rpcd reload
if test -f /tmp/luci-indexcache; then rm /tmp/luci-indexcache; fi
if test -d /tmp/luci-modulecache; then
	find /tmp/luci-modulecache -type f -name '*frpc*' -exec rm '{}' ';'
fi
/usr/sbin/frpc-multi-check
/usr/sbin/frpc-multi status
printf '%s\n' 'Full service, restricted RPC and LuCI files deployed.'
