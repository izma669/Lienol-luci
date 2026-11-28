include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-minidlna
LUCI_PKGARCH:=all
PKG_VERSION:=1.0.0
PKG_RELEASE:=1

include $(INCLUDE_DIR)/package.mk

define Package/$(PKG_NAME)
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=LuCI Support for miniDLNA
  DEPENDS:=+minidlna
  PKGARCH:=all
endef

define Package/$(PKG_NAME)/description
  LuCI Support for miniDLNA with remote DLNA relay support.
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
endef

define Build/Compile
endef

define Package/$(PKG_NAME)/install
	$(INSTALL_DIR) $(1)/usr/lib/lua/luci
	cp -pR ./luasrc/* $(1)/usr/lib/lua/luci
	$(INSTALL_DIR) $(1)/usr/libexec
	$(INSTALL_DIR) $(1)/etc/uci-defaults
	cp -pR ./root/* $(1)/
	chmod 755 $(1)/usr/libexec/ssdp-relay.lua
endef

$(eval $(call BuildPackage,$(PKG_NAME)))
