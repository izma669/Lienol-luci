module("luci.controller.remotebroadcast", package.seeall)

function index()
	entry({"admin", "services", "remotebroadcast"}, cbi("remotebroadcast"), "远程广播").leaf = true
	entry({"admin", "services", "remotebroadcast_probe"}, call("action_probe")).leaf = true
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
