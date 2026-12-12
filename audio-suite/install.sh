#!/bin/sh
# Manual install on the router. Run from the repository root as root.
set -e
cp -a applications/luci-app-audiomix/root/. /
cp -a system/etc/. /etc/
cp -a system/usr/. /usr/
cp -a applications/luci-app-gmediarender/luasrc/controller/. /usr/lib/lua/luci/controller/
cp -a applications/luci-app-gmediarender/luasrc/model/. /usr/lib/lua/luci/model/
cp -a applications/luci-app-gmediarender/luasrc/view/. /usr/lib/lua/luci/view/
cp -a applications/luci-app-snapcast/luasrc/controller/. /usr/lib/lua/luci/controller/
cp -a applications/luci-app-snapcast/luasrc/view/. /usr/lib/lua/luci/view/
cp -a applications/luci-app-snapclient/luasrc/model/. /usr/lib/lua/luci/model/
cp -a applications/luci-app-snapclient/luasrc/view/. /usr/lib/lua/luci/view/
cp -a luci/owntone/model.lua /usr/lib/lua/luci/model/cbi/owntone.lua
cp -a luci/owntone/controller.lua /usr/lib/lua/luci/controller/owntone.lua
cp -a luci/owntone/status.htm /usr/lib/lua/luci/view/owntone/owntone_status.htm
cp -a luci/gmediarender/footer.htm /usr/lib/lua/luci/view/themes/bootstrap/footer.htm
chmod 755 /usr/bin/audiomix-*.sh /usr/bin/owntone-*.sh /usr/bin/usb-audio-refresh.sh /usr/bin/input-rate.sh
chmod 755 /etc/init.d/audiomix-*
rm -rf /tmp/luci-modulecache/* /tmp/luci-indexcache* 2>/dev/null || true
/etc/init.d/uhttpd restart
echo "installed; review /etc/config/audiomix before enabling services"
