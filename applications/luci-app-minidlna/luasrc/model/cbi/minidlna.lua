-- Copyright 2012 Gabor Juhos <juhosg@openwrt.org>
-- Licensed to the public under the Apache License 2.0.

local m, s, o

m = Map("minidlna", translate("miniDLNA"),
	translate("MiniDLNA is server software with the aim of being fully compliant with DLNA/UPnP-AV clients."))

m:section(SimpleSection).template  = "minidlna_status"

s = m:section(TypedSection, "minidlna", "miniDLNA Settings")
s.addremove = false
s.anonymous = true

s:tab("general", translate("General Settings"))
s:tab("advanced", translate("Advanced Settings"))
s:tab("relay", translate("远程广播"))

o = s:taboption("general", Flag, "enabled", translate("Enable:"))
o.rmempty = false

function o.write(self, section, value)
	if value == "1" then
		luci.sys.init.enable("minidlna")
		luci.sys.call("/etc/init.d/minidlna start >/dev/null")
	else
		luci.sys.call("/etc/init.d/minidlna stop >/dev/null")
		luci.sys.init.disable("minidlna")
	end

	return Flag.write(self, section, value)
end

o = s:taboption("general", Value, "port", translate("Port:"),
	translate("Port for HTTP (descriptions, SOAP, media transfer) traffic."))
o.datatype = "port"
o.default = 8200

o = s:taboption("general", Flag, "ipv6_wan", "允许 IPv6 外网访问",
	"开启后放行 ip6tables 的本机 TCP 端口，外网 IPv6 客户端可直接访问 DLNA（HTTP/SOAP/媒体流）。DLNA 自动发现（SSDP）仍走 IPv4。")
o.default = 0
o.rmempty = false

function o.write(self, section, value)
	Flag.write(self, section, value)
	luci.sys.call("/etc/init.d/minidlna restart >/dev/null 2>&1")
end


o = s:taboption("general", Value, "interface", translate("Interfaces:"),
	translate("Network interfaces to serve."))

o.template = "cbi/network_ifacelist"
o.widget   = "checkbox"
o.nocreate = true

function o.cfgvalue(self, section)
	local rv = { }
	local val = Value.cfgvalue(self, section)
	if val then
		local ifc
		for ifc in val:gmatch("[^,%s]+") do
			rv[#rv+1] = ifc
		end
	end
	return rv
end

function o.write(self, section, value)
	local rv = { }
	local ifc
	for ifc in luci.util.imatch(value) do
		rv[#rv+1] = ifc
	end
	Value.write(self, section, table.concat(rv, ","))
end


o = s:taboption("general", Value, "friendly_name", translate("Friendly name:"),
	translate("Set this if you want to customize the name that shows up on your clients."))
o.rmempty = true
o.placeholder = "OpenWrt DLNA Server"

o = s:taboption("advanced", Value, "db_dir", translate("Database directory:"),
	translate("Set this if you would like to specify the directory where you want MiniDLNA to store its database and album art cache."))
o.rmempty = true
o.placeholder = "/var/cache/minidlna"

o = s:taboption("advanced", Value, "log_dir", translate("Log directory:"),
	translate("Set this if you would like to specify the directory where you want MiniDLNA to store its log file."))
o.rmempty = true
o.placeholder = "/var/log"

o = s:taboption("advanced", ListValue, "log_level", translate("Log level:"),
	translate("Set the verbosity of the log file."))
o:value("error", translate("Error"))
o:value("warn", translate("Warning"))
o:value("info", translate("Info"))
o:value("debug", translate("Debug"))
o.default = "error"
o.rmempty = true

s:taboption("advanced", Flag, "inotify", translate("Enable inotify:"),
	translate("Set this to enable inotify monitoring to automatically discover new files."))

s:taboption("advanced", Flag, "enable_tivo", translate("Enable TIVO:"),
	translate("Set this to enable support for streaming .jpg and .mp3 files to a TiVo supporting HMO."))
o.rmempty = true

s:taboption("advanced", Flag, "wide_links", translate("Allow wide links:"),
	translate("Set this to allow serving content outside the media root (via symlinks)."))
o.rmempty = true

o = s:taboption("advanced", Flag, "strict_dlna", translate("Strict to DLNA standard:"),
	translate("Set this to strictly adhere to DLNA standards. This will allow server-side downscaling of very large JPEG images, which may hurt JPEG serving performance on (at least) Sony DLNA products."))
o.rmempty = true

o = s:taboption("advanced", Flag, "enable_subtitles", translate("Enable subtitles:"),
	translate("Enable generic subtitle support for all clients."))
o.default = 1
o.rmempty = true

o = s:taboption("advanced", Value, "max_connections", translate("Maximum connections:"),
	translate("Maximum number of simultaneous connections."))
o.datatype = "uinteger"
o.placeholder = 50
o.rmempty = true

o = s:taboption("advanced", Flag, "merge_media_dirs", translate("Merge media directories:"),
	translate("Do not add an extra directory level when multiple media directories are configured."))
o.rmempty = true

o = s:taboption("advanced", Flag, "expose_cue", translate("Expose CUE files:"),
	translate("Index .cue files and expose them as DLNA items."))
o.default = 0

o = s:taboption("advanced", Flag, "expose_lrc", translate("Expose LRC lyrics:"),
	translate("Index .lrc lyric files and expose them as DLNA items."))
o.default = 0

o = s:taboption("advanced", Value, "force_sort_criteria", translate("Force sort criteria:"),
	translate("Force sorting by a given criteria (e.g. +dc:title). Prefix with ! to force alphanumeric sorting."))
o.placeholder = "+dc:title"
o.rmempty = true

o = s:taboption("advanced", ListValue, "tivo_discovery", translate("TiVo discovery protocol:"),
	translate("Discovery protocol used for TiVo support. 'bonjour' requires Avahi; 'beacon' sends broadcasts."))
o:value("bonjour", translate("Bonjour"))
o:value("beacon", translate("Beacon"))
o.rmempty = true

o = s:taboption("advanced", Value, "presentation_url", translate("Presentation URL:"))
o.rmempty = true
o.placeholder = "http://192.168.1.1/"

o = s:taboption("advanced", Value, "notify_interval", translate("Notify interval:"),
	translate("Notify interval in seconds."))
o.datatype = "uinteger"
o.placeholder = 900

o = s:taboption("advanced", Value, "serial", translate("Announced serial number:"),
	translate("Serial number the miniDLNA daemon will report to clients in its XML description."))
o.placeholder = "12345678"

o = s:taboption("advanced", Value, "model_number", translate("Announced model number:"),
	translate("Model number the miniDLNA daemon will report to clients in its XML description."))
o.placeholder = "1"

o = s:taboption("advanced", Value, "model_name", translate("Announced model name:"),
	translate("Model name the miniDLNA daemon will report to clients in its XML description."))
o.rmempty = true
o.placeholder = "Windows Media Connect compatible (MiniDLNA)"

o = s:taboption("advanced", Value, "minissdpsocket", translate("miniSSDP socket:"),
	translate("Specify the path to the MiniSSDPd socket."))
o.rmempty = true
o.placeholder = "/var/run/minissdpd.sock"

o = s:taboption("general", ListValue, "root_container", translate("Root container:"))
o:value(".", translate("Standard container"))
o:value("B", translate("Browse directory"))
o:value("M", translate("Music"))
o:value("V", translate("Video"))
o:value("P", translate("Pictures"))

s:taboption("general", DynamicList, "media_dir", translate("Media directories:"),
	translate("Set this to the directory you want scanned. If you want to restrict the directory to a specific content type, you can prepend the type ('A' for audio, 'V' for video, 'P' for images), followed by a comma, to the directory (eg. A,/mnt/media/Music). Multiple directories can be specified."))


o = s:taboption("general", DynamicList, "album_art_names", translate("Album art names:"),
	translate("This is a list of file names to check for when searching for album art."))
o.rmempty = true
o.placeholder = "Cover.jpg"

function o.cfgvalue(self, section)
	local rv = { }

	local val = Value.cfgvalue(self, section)
	if type(val) == "table" then
		val = table.concat(val, "/")
	elseif not val then
		val = ""
	end

	local file
	for file in val:gmatch("[^/%s]+") do
		rv[#rv+1] = file
	end

	return rv
end

function o.write(self, section, value)
	local rv = { }
	local file
	for file in luci.util.imatch(value) do
		rv[#rv+1] = file
	end
	Value.write(self, section, table.concat(rv, "/"))
end



o = s:taboption("relay", Flag, "relay_enabled", translate("启用远程广播:"),
	translate("把公网 DLNA 服务器以本地设备形式广播给内网设备。"))
o.default = "0"
o.rmempty = false

-- 显示 miniDLNA 自身端口，避免用户重复使用
local cur = luci.model.uci.cursor()
local own_port = cur:get("minidlna", "config", "port") or "8200"
o = s:taboption("relay", Value, "_own_port", translate("本机 miniDLNA 服务器端口:"),
	translate("本机 miniDLNA 的 HTTP 端口，下面的「本地端口」不能与它重复。"))
o.readonly = true
o.rmempty = false
function o.cfgvalue(self, section)
	return tostring(own_port)
end
function o.write(self, section, value)
	-- 仅展示，不保存
end

o = s:taboption("relay", DummyValue, "_relay_style")
o.rawhtml = true
o.value = [[<style>
input[name$=".url"] { width: 560px !important; max-width: 100%; box-sizing: border-box; }
input[name$=".port"] { width: 80px !important; box-sizing: border-box; }
</style>]]

-- 一行一台：启用 | DNAT | 本地端口 | 远程描述地址
s2 = m:section(TypedSection, "relay", translate("远程 DLNA 服务器"),
	translate("每行一台。本地端口必须等于远端监听端口，且不能与 miniDLNA 自身端口重复。"))
s2.anonymous = true
s2.addremove = true
s2.template = "cbi/tblsection"

o = s2:option(Flag, "enabled", translate("启用"))
o.default = "1"
o.rmempty = false
o.description = translate("取消后这台不参与广播")

o = s2:option(Flag, "dnat", translate("DNAT"))
o.default = "1"
o.rmempty = false
o.description = translate("勾选：由路由器转发（局域网地址）；取消：直接广播远端公网地址")

o = s2:option(Value, "port", translate("本地端口"))
o.placeholder = "8200"
o.datatype = "port"
o.rmempty = true
o.description = translate("留空表示沿用地址里的端口")

o = s2:option(Value, "url", translate("远程描述地址"))
o.placeholder = "http://host:8200/rootDesc.xml"
o.rmempty = false
o.description = translate("远端的 rootDesc.xml 地址")

-- 保存后自动重启服务，让广播/端口映射立即生效
function m.on_after_commit(self)
	luci.sys.call("(/etc/init.d/minidlna restart >/dev/null 2>&1 &)")
end

return m
