#
# Copyright (C) 2008-2014 The LuCI Team <luci@lists.subsignal.org>
#
# This is free software, licensed under the Apache License, Version 2.0 .
#

include $(TOPDIR)/rules.mk

LUCI_TITLE:=LuCI Support for miniDLNA
LUCI_DEPENDS:=+minidlna

define Package/luci-app-minidlna/postinst
#!/bin/sh
[ -f /usr/libexec/ssdp-relay.lua ] && chmod 755 /usr/libexec/ssdp-relay.lua
exit 0
endef

include ../../luci.mk
