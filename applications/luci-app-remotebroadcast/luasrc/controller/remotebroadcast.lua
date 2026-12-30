module("luci.controller.remotebroadcast", package.seeall)

function index()
	entry({"admin", "multimedia", "remotebroadcast"}, cbi("remotebroadcast"), "远程广播").leaf = true
	entry({"admin", "multimedia", "remotebroadcast_probe"}, call("action_probe")).leaf = true
	entry({"admin", "multimedia", "remotebroadcast_status"}, call("action_status")).leaf = true
end

local function shq(s)
	return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

local function fetch(url)
	local q = shq(url)
	local body = luci.sys.exec("curl -fsSL --connect-timeout 2 --max-time 3 " .. q .. " 2>/dev/null") or ""
	local ip = luci.sys.exec("curl -s -o /dev/null -w '%{remote_ip}' --connect-timeout 2 --max-time 3 " .. q .. " 2>/dev/null") or ""
	return body, (ip:gsub("%s+$", ""))
end

function action_probe()
	local raw = luci.http.formvalue("url") or ""
	raw = raw:gsub("%s+$", ""):gsub("^%s+", "")
	local out = { ok = false }
	if not raw:match("^https?://[%w%._%-%[%]:]+") then
		out.msg = "地址不合法"
		luci.http.prepare_content("application/json")
		luci.http.write_json(out)
		return
	end

	local scheme, authority, path = raw:match("^(https?)://([^/]+)(/.*)$")
	if not scheme then
		scheme, authority = raw:match("^(https?)://([^/]+)$")
		path = ""
	end
	if not authority then
		out.msg = "地址不合法"
		luci.http.prepare_content("application/json")
		luci.http.write_json(out)
		return
	end
	path = path or ""
	local base = scheme .. "://" .. authority
	local dir = path:match("^(.*/)") or ""

	local urls = {}
	local function add(u) urls[#urls + 1] = u end

	if path ~= "" then
		if path:lower():match("%.xml$") then
			add(base .. path)
		else
			add(base .. path)
			add(base .. dir .. "rootDesc.xml")
			add(base .. dir .. "description.xml")
			add(base .. dir .. "desc.xml")
			add(base .. dir .. "DeviceDescription.xml")
			add(base .. dir .. "upnp/desc.xml")
			add(base .. dir .. "dd.xml")
		end
	else
		add(base .. "/")
		add(base .. "/rootDesc.xml")
		add(base .. "/description.xml")
		add(base .. "/desc.xml")
		add(base .. "/DeviceDescription.xml")
		add(base .. "/upnp/desc.xml")
		add(base .. "/dd.xml")
	end

	local tried = 0
	for _, u in ipairs(urls) do
		tried = tried + 1
		local body, ip = fetch(u)
		if body ~= "" and body:find("<root", 1, true) then
			out.ok = true
			out.url = u
			out.ip = ip
			out.name = body:match("<friendlyName>([^<]+)</friendlyName>")
			out.type = body:match("<deviceType>([^<]+)</deviceType>")
			out.size = #body
			out.msg = "可达"
			out.tried = tried
			luci.http.prepare_content("application/json")
			luci.http.write_json(out)
			return
		end
	end

	out.ok = false
	out.msg = "未找到描述文件（已尝试 " .. tried .. " 个常见路径）"
	luci.http.prepare_content("application/json")
	luci.http.write_json(out)
end

function action_status()
	local sys = require "luci.sys"
	local ps = sys.exec("ps | grep '[r]emotebroadcast.lua' | awk '{print $1}' 2>/dev/null") or ""
	local pid = ps:match("%d+") or ""
	local nat = sys.exec("iptables -t nat -S SSDPRELAY 2>/dev/null | grep -c '^-A SSDPRELAY'") or "0"
	nat = nat:match("%d+") or "0"
	local servers = sys.exec("grep -c '^config server' /etc/config/remotebroadcast 2>/dev/null") or "0"
	servers = servers:match("%d+") or "0"
	local log = sys.exec("tail -n 8 /tmp/remotebroadcast.log 2>/dev/null") or ""
	local uci = require("luci.model.uci").cursor()
	local enabled = uci:get("remotebroadcast", "main", "enabled") or uci:get_first("remotebroadcast", "relay", "enabled") or "0"
	luci.http.prepare_content("application/json")
	luci.http.write_json({ running = pid ~= "", pid = pid, enabled = enabled, servers = tonumber(servers) or 0, nat = tonumber(nat) or 0, log = log })
end
