include $(TOPDIR)/rules.mk

LUCI_TITLE:=LuCI Support for miniDLNA
LUCI_DEPENDS:=+minidlna
LUCI_PKGARCH:=all

PKG_NAME:=luci-app-minidlna
PKG_VERSION:=1.0.0
PKG_RELEASE:=1

include ../../luci.mk

define Package/luci-app-minidlna/postinst
#!/bin/sh
[ -f /usr/libexec/ssdp-relay.lua ] && chmod 755 /usr/libexec/ssdp-relay.lua
exit 0
endef
