module("luci.controller.admin.snapclient", package.seeall)

function index()
	entry({"admin", "services", "snapclient"}, template("snapclient"), _("Snapclient"), 61).dependent = false
	entry({"admin", "services", "snapclient", "status"}, call("action_status")).leaf = true
	entry({"admin", "services", "snapclient", "save"}, call("action_save")).leaf = true
	entry({"admin", "services", "snapclient", "ctl"}, call("action_ctl")).leaf = true
end

local function get_opts()
	local fs = require "nixio.fs"
	local txt = fs.readfile("/etc/default/snapclient") or ""
	local opts = txt:match('SNAPCLIENT_OPTS="([^"]*)"') or txt:match("SNAPCLIENT_OPTS='([^']*)'") or ""
	local host = opts:match("%-h%s+([%w%.:%-]+)") or ""
	local port = opts:match("%-p%s+(%d+)") or "1704"
	local lat = opts:match("%-s%s+(%d+)") or "3"
	local card = opts:match("%-d%s+hw:([%w%_%-]+),0") or ""
	return host, port, lat, card
end

function action_status()
	local sys = require "luci.sys"
	local running = sys.call("pidof snapclient >/dev/null 2>&1") == 0
	local ver = (sys.exec("snapclient --version 2>/dev/null | head -n 1") or ""):gsub("%s+$", "")
	local host, port, lat, card = get_opts()
	local cards = {}
	local txt = sys.exec("cat /proc/asound/cards 2>/dev/null") or ""
	for num, name in txt:gmatch("(%d+)%s+%[([^%]]+)%]") do
		name = name:gsub("%s+$", "")
		if name ~= "Loopback" then cards[#cards + 1] = { num = tonumber(num), name = name } end
	end
	luci.http.prepare_content("application/json")
	luci.http.write_json({ running = running, version = ver, host = host, port = port, latency = lat, card = card, cards = cards })
end

function action_save()
	local sys = require "luci.sys"
	local fs = require "nixio.fs"
	local host = luci.http.formvalue("host") or ""
	local port = luci.http.formvalue("port") or "1704"
	local lat = luci.http.formvalue("latency") or "3"
	local card = luci.http.formvalue("card") or ""
	if not host:match("^[%w%.:%-]+$") then host = "" end
	if not port:match("^%d+$") then port = "1704" end
	if not lat:match("^%d+$") then lat = "3" end
	if not card:match("^[%w%_%-]+$") then card = "" end
	local opts = "-h " .. host .. " -p " .. port .. " -s " .. lat
	if card ~= "" then opts = opts .. " -d hw:" .. card .. ",0" end
	fs.writefile("/etc/default/snapclient", 'SNAPCLIENT_OPTS="' .. opts .. '"\n')
	sys.exec("/etc/init.d/snapclient restart >/dev/null 2>&1")
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = true, opts = opts })
end

function action_ctl()
	local sys = require "luci.sys"
	local op = luci.http.formvalue("op") or "restart"
	if op ~= "start" and op ~= "stop" and op ~= "restart" then op = "restart" end
	sys.exec("/etc/init.d/snapclient " .. op .. " >/dev/null 2>&1")
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = true, op = op })
end
