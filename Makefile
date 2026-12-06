SHELL := /bin/sh
.DEFAULT_GOAL := all
.DELETE_ON_ERROR:

ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
WORK_DIR ?= $(HOME)/.cache/openwrt-frpc-multi/build
OUTPUT_DIR ?= $(ROOT)/bin/packages
SOURCE_DATE_EPOCH ?= 0
export SOURCE_DATE_EPOCH
APK ?= apk
FAKEROOT ?= fakeroot
APK_SIGN_KEY ?=
PO2LMO ?= po2lmo

PACKAGES := frpc-multi luci-app-frpc-multi luci-i18n-frpc-multi-zh-cn
SOURCE_luci-i18n-frpc-multi-zh-cn := luci-app-frpc-multi

.PHONY: all ipk apk clean help $(PACKAGES) $(addsuffix -apk,$(PACKAGES))
all: ipk
ipk: $(PACKAGES)
apk: $(addsuffix -apk,$(PACKAGES))

# Keep versions and dependencies aligned with the SDK package definitions.
define Package
$(1)_VERSION := $$(shell sed -n 's/^PKG_VERSION:=//p' "$(ROOT)/package/$(2)/Makefile")
$(1)_RELEASE := $$(shell sed -n 's/^PKG_RELEASE:=//p' "$(ROOT)/package/$(2)/Makefile")
$(1)_DEPENDS := $$(shell sed -n '/^define Package\/$(1)$$$$/,/^endef$$$$/s/^  DEPENDS:=//p' "$(ROOT)/package/$(2)/Makefile" | sed 's/+//g; s/ /, /g')
$(1)_TITLE := $$(shell sed -n '/^define Package\/$(1)$$$$/,/^endef$$$$/s/^  TITLE:=//p' "$(ROOT)/package/$(2)/Makefile")
$(1)_LICENSE := $$(shell sed -n 's/^PKG_LICENSE:=//p' "$(ROOT)/package/$(2)/Makefile")
$(1):
	@set -eu; umask 022; \
	command -v tar >/dev/null; \
	command -v gzip >/dev/null; \
	mkdir -p "$(WORK_DIR)" "$(OUTPUT_DIR)"; \
	stage=$$$$(mktemp -d "$(WORK_DIR)/$(1).XXXXXX"); \
	trap 'rm -rf "$$$$stage"' EXIT HUP INT TERM; \
	mkdir -p "$$$$stage/control" "$$$$stage/data" "$$$$stage/ipk"; \
	$(INSTALL_$(1)); \
	install -d "$$$$stage/data/usr/share/licenses/$(1)"; \
	install -m 0644 "$(ROOT)/LICENSE" "$$$$stage/data/usr/share/licenses/$(1)/LICENSE"; \
	printf '%s\n' \
		'Package: $(1)' \
		'Version: $$($(1)_VERSION)-$$($(1)_RELEASE)' \
		'Depends: $$($(1)_DEPENDS)' \
		'Architecture: all' \
		'License: $$($(1)_LICENSE)' \
		'Section: $$(SECTION_$(1))' \
		'Priority: optional' \
		'Description: $$($(1)_TITLE)' \
		> "$$$$stage/control/control"; \
	if [ '$(1)' = frpc-multi ]; then \
		printf '%s\n' '/etc/config/frpc-multi' > "$$$$stage/control/conffiles"; \
	fi; \
	install -m 0755 "$(ROOT)/scripts/ipk-postinst" "$$$$stage/control/postinst"; \
	install -m 0755 "$(ROOT)/scripts/ipk-prerm" "$$$$stage/control/prerm"; \
	chmod 0644 "$$$$stage/control/control"; \
	printf '2.0\n' > "$$$$stage/ipk/debian-binary"; \
	for part in control data; do \
		tar --sort=name --format=gnu --owner=0 --group=0 --numeric-owner \
			--mtime="@$(SOURCE_DATE_EPOCH)" -C "$$$$stage/$$$$part" \
			-cf "$$$$stage/$$$$part.tar" .; \
		gzip -n -9 < "$$$$stage/$$$$part.tar" > "$$$$stage/ipk/$$$$part.tar.gz"; \
	done; \
	name='$(1)_$$($(1)_VERSION)-$$($(1)_RELEASE)_all.ipk'; \
	tar --sort=name --format=gnu --owner=0 --group=0 --numeric-owner \
		--mtime="@$(SOURCE_DATE_EPOCH)" -C "$$$$stage/ipk" \
		-cf "$$$$stage/package.tar" ./debian-binary ./control.tar.gz ./data.tar.gz; \
	gzip -n -9 < "$$$$stage/package.tar" > "$$$$stage/$$$$name"; \
	install -m 0644 "$$$$stage/$$$$name" "$(OUTPUT_DIR)/.$$$$name.tmp"; \
	mv -f "$(OUTPUT_DIR)/.$$$$name.tmp" "$(OUTPUT_DIR)/$$$$name"; \
	printf 'Built %s\n' "$(OUTPUT_DIR)/$$$$name"

$(1)-apk:
	@set -eu; umask 022; \
	command -v "$(APK)" >/dev/null; \
	command -v "$(FAKEROOT)" >/dev/null; \
	mkdir -p "$(WORK_DIR)" "$(OUTPUT_DIR)"; \
	stage=$$$$(mktemp -d "$(WORK_DIR)/$(1)-apk.XXXXXX"); \
	trap 'rm -rf "$$$$stage"' EXIT HUP INT TERM; \
	mkdir -p "$$$$stage/data" "$$$$stage/scripts"; \
	$(INSTALL_$(1)); \
	install -d "$$$$stage/data/usr/share/licenses/$(1)" "$$$$stage/data/lib/apk/packages"; \
	install -m 0644 "$(ROOT)/LICENSE" "$$$$stage/data/usr/share/licenses/$(1)/LICENSE"; \
	if [ '$(1)' = frpc-multi ]; then \
		printf '%s\n' '/etc/config/frpc-multi' > "$$$$stage/data/lib/apk/packages/$(1).conffiles"; \
		csum=$$$$(sha256sum "$$$$stage/data/etc/config/frpc-multi"); \
		printf '/etc/config/frpc-multi %s\n' "$$$${csum%% *}" > "$$$$stage/data/lib/apk/packages/$(1).conffiles_static"; \
	fi; \
	(cd "$$$$stage/data" && find . -type f -printf '/%P\n' | LC_ALL=C sort) > "$$$$stage/$(1).list"; \
	mv "$$$$stage/$(1).list" "$$$$stage/data/lib/apk/packages/$(1).list"; \
	for hook in post-install post-upgrade pre-deinstall; do \
		{ printf '#!/bin/sh\nexport pkgname="$(1)"\n'; \
		  if [ "$$$$hook" = post-upgrade ]; then printf 'export PKG_UPGRADE=1\n'; fi; \
		  if [ "$$$$hook" = pre-deinstall ]; then \
			cat "$(ROOT)/scripts/apk-prerm"; \
		  else cat "$(ROOT)/scripts/apk-postinst"; fi; \
		} > "$$$$stage/scripts/$$$$hook"; \
	done; \
	name='$(1)-$$($(1)_VERSION)-r$$($(1)_RELEASE).apk'; \
	set --; \
	if [ -n "$(APK_SIGN_KEY)" ]; then set -- --sign "$(APK_SIGN_KEY)"; fi; \
	"$(FAKEROOT)" sh -ec 'chown -R 0:0 "$$$$1"; shift; exec "$$$$@"' sh "$$$$stage/data" \
		"$(APK)" mkpkg --xattrs=no --info 'name:$(1)' \
		--info 'version:$$($(1)_VERSION)-r$$($(1)_RELEASE)' --info 'arch:noarch' \
		--info 'license:$$($(1)_LICENSE)' --info 'description:$$($(1)_TITLE)' \
		--info 'depends:$$(subst $$(comma),,$$($(1)_DEPENDS))' \
		--info 'tags:openwrt:section=$$(SECTION_$(1))' \
		--script "post-install:$$$$stage/scripts/post-install" \
		--script "post-upgrade:$$$$stage/scripts/post-upgrade" \
		--script "pre-deinstall:$$$$stage/scripts/pre-deinstall" \
		--files "$$$$stage/data" --output "$$$$stage/$$$$name" "$$$$@"; \
	install -m 0644 "$$$$stage/$$$$name" "$(OUTPUT_DIR)/.$$$$name.tmp"; \
	mv -f "$(OUTPUT_DIR)/.$$$$name.tmp" "$(OUTPUT_DIR)/$$$$name"; \
	printf 'Built %s\n' "$(OUTPUT_DIR)/$$$$name"
endef

comma := ,
SECTION_frpc-multi := net
SECTION_luci-app-frpc-multi := luci
SECTION_luci-i18n-frpc-multi-zh-cn := luci

define INSTALL_frpc-multi
install -d "$$$$stage/data/etc/config" "$$$$stage/data/etc/init.d" \
	"$$$$stage/data/usr/sbin" "$$$$stage/data/usr/lib/lua/frpc_multi" \
	"$$$$stage/data/usr/libexec/rpcd"; \
install -m 0600 "$(ROOT)/package/frpc-multi/files/etc/config/frpc-multi" "$$$$stage/data/etc/config/"; \
install -m 0755 "$(ROOT)/package/frpc-multi/files/etc/init.d/frpc-multi" "$$$$stage/data/etc/init.d/"; \
install -m 0755 "$(ROOT)/package/frpc-multi/files/usr/sbin/"* "$$$$stage/data/usr/sbin/"; \
install -m 0755 "$(ROOT)/package/frpc-multi/files/usr/libexec/rpcd/frpc-multi" "$$$$stage/data/usr/libexec/rpcd/"; \
install -m 0644 "$(ROOT)/package/frpc-multi/files/usr/lib/lua/frpc_multi/"*.lua "$$$$stage/data/usr/lib/lua/frpc_multi/"
endef

define INSTALL_luci-app-frpc-multi
install -d "$$$$stage/data/www/luci-static/resources/view" \
	"$$$$stage/data/usr/share/luci/menu.d" "$$$$stage/data/usr/share/rpcd/acl.d"; \
install -m 0644 "$(ROOT)/package/luci-app-frpc-multi/htdocs/luci-static/resources/view/frpc-multi.js" "$$$$stage/data/www/luci-static/resources/view/"; \
install -m 0644 "$(ROOT)/package/luci-app-frpc-multi/root/usr/share/luci/menu.d/luci-app-frpc-multi.json" "$$$$stage/data/usr/share/luci/menu.d/"; \
install -m 0644 "$(ROOT)/package/luci-app-frpc-multi/root/usr/share/rpcd/acl.d/luci-app-frpc-multi.json" "$$$$stage/data/usr/share/rpcd/acl.d/"
endef

define INSTALL_luci-i18n-frpc-multi-zh-cn
command -v "$(PO2LMO)" >/dev/null; \
install -d "$$$$stage/data/usr/lib/lua/luci/i18n" "$$$$stage/data/etc/uci-defaults"; \
"$(PO2LMO)" "$(ROOT)/package/luci-app-frpc-multi/po/zh_Hans/frpc-multi.po" \
	"$$$$stage/data/usr/lib/lua/luci/i18n/frpc-multi.zh-cn.lmo"; \
chmod 0644 "$$$$stage/data/usr/lib/lua/luci/i18n/frpc-multi.zh-cn.lmo"; \
printf '%b\n' '#!/bin/sh' "uci set luci.languages.zh_cn='\0347\0256\0200\0344\0275\0223\0344\0270\0255\0346\0226\0207 (Simplified Chinese)'" \
	'uci commit luci' > "$$$$stage/data/etc/uci-defaults/luci-i18n-frpc-multi-zh-cn"; \
chmod 0755 "$$$$stage/data/etc/uci-defaults/luci-i18n-frpc-multi-zh-cn"
endef

$(foreach pkg,$(PACKAGES),$(eval $(call Package,$(pkg),$(or $(SOURCE_$(pkg)),$(pkg)))))

clean:
	rm -f -- $(foreach pkg,$(PACKAGES),"$(OUTPUT_DIR)/$(pkg)_$($(pkg)_VERSION)-$($(pkg)_RELEASE)_all.ipk")
	rm -f -- $(foreach pkg,$(PACKAGES),"$(OUTPUT_DIR)/$(pkg)-$($(pkg)_VERSION)-r$($(pkg)_RELEASE).apk")

help:
	@printf '%s\n' \
		'make                 Build all three architecture-independent OpenWrt IPKs' \
		'make apk             Build all three OpenWrt APKs using apk-tools 3 and fakeroot' \
		'make frpc-multi-apk   Build only the backend APK (also luci-app-frpc-multi-apk)' \
		'make frpc-multi      Build only the backend package' \
		'make luci-app-frpc-multi  Build only the LuCI package' \
		'make luci-i18n-frpc-multi-zh-cn  Build only the Simplified Chinese package' \
		'make clean           Remove IPKs and APKs for the current package versions' \
		'Overrides: OUTPUT_DIR=... WORK_DIR=... SOURCE_DATE_EPOCH=... PO2LMO=/path/to/po2lmo' \
		'APK options: APK=/path/to/apk FAKEROOT=/path/to/fakeroot APK_SIGN_KEY=/path/to/key'
