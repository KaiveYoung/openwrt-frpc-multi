include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-frpc-multi
PKG_VERSION:=0.3.1
PKG_RELEASE:=1
PKG_LICENSE:=MIT
PKG_BUILD_DEPENDS:=luci-base/host
PKG_FILE_DEPENDS:=$(CURDIR)/po

include $(INCLUDE_DIR)/package.mk

define Package/luci-app-frpc-multi
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=LuCI support for FRP multi-connection management
  DEPENDS:=+luci-base +frpc-multi
  PKGARCH:=all
endef

define Package/luci-app-frpc-multi/description
  Native LuCI JavaScript forms for the frpc-multi UCI configuration and RPC.
endef

define Package/luci-i18n-frpc-multi-zh-cn
  SECTION:=luci
  CATEGORY:=LuCI
  TITLE:=Simplified Chinese translation for luci-app-frpc-multi
  HIDDEN:=1
  DEFAULT:=LUCI_LANG_zh_Hans||(ALL&&m)
  DEPENDS:=+luci-app-frpc-multi
  PKGARCH:=all
endef

define Build/Prepare
	$(INSTALL_DIR) $(PKG_BUILD_DIR)
endef

define Build/Compile
	$(STAGING_DIR_HOSTPKG)/bin/po2lmo $(CURDIR)/po/zh_Hans/frpc-multi.po $(PKG_BUILD_DIR)/frpc-multi.zh-cn.lmo
endef

define Package/luci-app-frpc-multi/install
	$(INSTALL_DIR) $(1)/www/luci-static/resources/view
	$(INSTALL_DATA) ./htdocs/luci-static/resources/view/frpc-multi.js $(1)/www/luci-static/resources/view/
	$(INSTALL_DIR) $(1)/usr/share/luci/menu.d $(1)/usr/share/rpcd/acl.d
	$(INSTALL_DATA) ./root/usr/share/luci/menu.d/luci-app-frpc-multi.json $(1)/usr/share/luci/menu.d/
	$(INSTALL_DATA) ./root/usr/share/rpcd/acl.d/luci-app-frpc-multi.json $(1)/usr/share/rpcd/acl.d/
	$(INSTALL_DIR) $(1)/usr/share/licenses/luci-app-frpc-multi
	$(INSTALL_DATA) $(CURDIR)/../../LICENSE $(1)/usr/share/licenses/luci-app-frpc-multi/LICENSE
endef

define Package/luci-i18n-frpc-multi-zh-cn/install
	$(INSTALL_DIR) $(1)/usr/lib/lua/luci/i18n $(1)/etc/uci-defaults
	$(INSTALL_DATA) $(PKG_BUILD_DIR)/frpc-multi.zh-cn.lmo $(1)/usr/lib/lua/luci/i18n/frpc-multi.zh-cn.lmo
	printf '%b\n' '#!/bin/sh' "uci set luci.languages.zh_cn='\0347\0256\0200\0344\0275\0223\0344\0270\0255\0346\0226\0207 (Simplified Chinese)'" \
		'uci commit luci' > $(1)/etc/uci-defaults/luci-i18n-frpc-multi-zh-cn
	chmod 0755 $(1)/etc/uci-defaults/luci-i18n-frpc-multi-zh-cn
	$(INSTALL_DIR) $(1)/usr/share/licenses/luci-i18n-frpc-multi-zh-cn
	$(INSTALL_DATA) $(CURDIR)/../../LICENSE $(1)/usr/share/licenses/luci-i18n-frpc-multi-zh-cn/LICENSE
endef

$(eval $(call BuildPackage,luci-app-frpc-multi))
$(eval $(call BuildPackage,luci-i18n-frpc-multi-zh-cn))
