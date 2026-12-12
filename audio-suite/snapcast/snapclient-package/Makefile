include $(TOPDIR)/rules.mk

PKG_NAME:=snapclient025
PKG_VERSION:=0.25.0
PKG_RELEASE:=1

include $(INCLUDE_DIR)/package.mk

ifeq ($(CONFIG_TARGET_ar71xx),y)
  SNAPDIR:=mips-be
  LOADER:=ld-musl-mips-sf.so.1
else ifeq ($(CONFIG_TARGET_ramips),y)
  SNAPDIR:=mipsel
  LOADER:=ld-musl-mipsel-sf.so.1
else
  SNAPDIR:=mips-be
  LOADER:=ld-musl-mips-sf.so.1
endif

define Package/snapclient025
  SECTION:=sound
  CATEGORY:=Sound
  TITLE:=Snapcast client 0.25 (prebuilt, bundled musl runtime)
  DEPENDS:=@(TARGET_ar71xx||TARGET_ramips)
  CONFLICTS:=snapclient
  PROVIDES:=snapclient
endef

define Package/snapclient025/description
 Snapcast client 0.25.0.
 Supports big-endian ar71xx and little-endian ramips (MT7620/MT7621).
 Ships its own musl runtime, libstdc++ and codec libraries, so it runs on
 older uClibc 15.05 rootfs images.
 Failed-to-get-chunk logging is throttled to once every 3 seconds.
endef

define Build/Compile
endef

define Package/snapclient025/install
	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) ./files/$(SNAPDIR)/snapclient $(1)/usr/bin/snapclient
	$(INSTALL_DIR) $(1)/usr/lib/snapclient025
	for n in libatomic.so.1 libasound.so.2 libogg.so.0 libvorbisidec.so.1 libFLAC.so.8 libopus.so.0 libsoxr.so.0 libstdc++.so.6 libgcc_s.so.1; do \
		$(INSTALL_BIN) ./files/$(SNAPDIR)/lib/$$n $(1)/usr/lib/snapclient025/; \
	done
	ln -sf /lib/$(LOADER) $(1)/usr/lib/snapclient025/libc.so
	$(INSTALL_DIR) $(1)/lib
	$(INSTALL_BIN) ./files/$(SNAPDIR)/$(LOADER) $(1)/lib/$(LOADER)
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/snapclient.init $(1)/etc/init.d/snapclient
	$(INSTALL_BIN) ./files/soundcard-cap.sh $(1)/usr/bin/soundcard-cap.sh
	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_CONF) ./files/snapclient.config $(1)/etc/config/snapclient
endef

$(eval $(call BuildPackage,snapclient025))
