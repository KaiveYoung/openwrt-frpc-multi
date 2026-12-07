include $(TOPDIR)/rules.mk

PKG_NAME:=frpc-multi
PKG_VERSION:=0.3.1
PKG_RELEASE:=1
PKG_LICENSE:=MIT

include $(INCLUDE_DIR)/package.mk

define Package/frpc-multi
  SECTION:=net
  CATEGORY:=Network
  SUBMENU:=VPN
  TITLE:=FRP multi-connection manager
  DEPENDS:=+frpc +lua +libuci-lua +libubus-lua +luci-lib-jsonc +luci-lib-nixio +flock
  PKGARCH:=all
endef

define Package/frpc-multi/description
  Independent procd instances, typed TOML generation and restricted RPC
  management for frpc 0.66.0. Does not modify existing FRP services.
endef

define Package/frpc-multi/conffiles
/etc/config/frpc-multi
endef

define Build/Compile
endef

define Package/frpc-multi/install
	$(INSTALL_DIR) $(1)/etc/config $(1)/etc/init.d $(1)/usr/sbin $(1)/usr/lib/lua/frpc_multi $(1)/usr/libexec/rpcd
	$(INSTALL_DATA) ./files/etc/config/frpc-multi $(1)/etc/config/frpc-multi
	chmod 600 $(1)/etc/config/frpc-multi
	$(INSTALL_BIN) ./files/usr/sbin/frpc-multi-check $(1)/usr/sbin/frpc-multi-check
	$(INSTALL_BIN) ./files/usr/sbin/frpc-multi $(1)/usr/sbin/frpc-multi
	$(INSTALL_BIN) ./files/etc/init.d/frpc-multi $(1)/etc/init.d/frpc-multi
	$(INSTALL_BIN) ./files/usr/libexec/rpcd/frpc-multi $(1)/usr/libexec/rpcd/frpc-multi
	$(INSTALL_DATA) ./files/usr/lib/lua/frpc_multi/*.lua $(1)/usr/lib/lua/frpc_multi/
	$(INSTALL_DIR) $(1)/usr/share/licenses/frpc-multi
	$(INSTALL_DATA) $(CURDIR)/../../LICENSE $(1)/usr/share/licenses/frpc-multi/LICENSE
endef

$(eval $(call BuildPackage,frpc-multi))
