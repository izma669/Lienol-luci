module("luci.controller.admin.snapcast", package.seeall)

function index()
	entry({"admin", "services", "snapcast"}, template("snapcast"), _("Snapcast"), 60).dependent = false
	entry({"admin", "services", "snapcast", "status"}, call("action_status")).leaf = true
	entry({"admin", "services", "snapcast", "save"}, call("action_save")).leaf = true
	entry({"admin", "services", "snapcast", "latency"}, call("action_latency")).leaf = true
	entry({"admin", "services", "snapcast", "volume"}, call("action_volume")).leaf = true
	entry({"admin", "services", "snapcast", "ctl"}, call("action_ctl")).leaf = true
end

local function read_conf()
	local fs = require "nixio.fs"
	local txt = fs.readfile("/etc/snapserver.conf") or ""
	local cfg = { port = "1704", http_port = "1780", source = "pipe:///tmp/snapfifo?name=camilla", codec = "pcm", buffer = "100", sampleformat = "44100:16:2" }
	local sec = ""
	for line in txt:gmatch("[^\r\n]+") do
		local s = line:match("^%s*%[([^%]]+)%]")
		if s then
			sec = s
		else
			local k, v = line:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
			if k then
				if sec == "server" and k == "port" then cfg.port = v end
				if sec == "http" and k == "port" then cfg.http_port = v end
				if sec == "stream" then
					if k == "source" then cfg.source = v end
					if k == "codec" then cfg.codec = v end
					if k == "buffer" then cfg.buffer = v end
					if k == "sampleformat" then cfg.sampleformat = v end
				end
			end
		end
	end
	return cfg
end

local function write_conf(cfg)
	local fs = require "nixio.fs"
	local src = cfg.source ~= "" and cfg.source or "pipe:///tmp/snapfifo?name=camilla"
	local sf = cfg.sampleformat ~= "" and cfg.sampleformat or "44100:16:2"
	local txt = string.format([[[server]
host = 0.0.0.0
port = %s

[http]
enabled = true
port = %s
doc_root = /usr/share/snapserver/snapweb/

[stream]
source = %s
sampleformat = %s
codec = %s
buffer = %s

[logging]
filter = *:info,ControlServer:fatal
]], cfg.port, cfg.http_port, src, sf, cfg.codec, cfg.buffer)
	return fs.writefile("/etc/snapserver.conf", txt)
end

local function rpc_status(port)
	local sys = require "luci.sys"
	local body = '{"id":1,"jsonrpc":"2.0","method":"Server.GetStatus"}'
	local cmd = "curl -s --max-time 2 -H 'Content-Type: application/json' -d '" .. body:gsub("'", "'\\''") .. "' http://127.0.0.1:" .. port .. "/jsonrpc 2>/dev/null"
	return sys.exec(cmd) or ""
end

function action_status()
	local sys = require "luci.sys"
	local jsonc = require "luci.jsonc"
	local cfg = read_conf()
	local running = sys.call("pidof snapserver >/dev/null 2>&1") == 0
	local ver = (sys.exec("snapserver --version 2>/dev/null | head -n 1") or ""):gsub("%s+$", "")
	local clients, streams = {}, {}
	local raw = rpc_status(cfg.http_port)
	if raw ~= "" then
		local ok, obj = pcall(jsonc.parse, raw)
		if ok and type(obj) == "table" and obj.result and obj.result.server then
			local srv = obj.result.server
			for _, st in ipairs(srv.streams or {}) do
				streams[#streams + 1] = { id = st.id or "", status = st.status or "", uri = (st.uri and st.uri.raw) or "" }
			end
			for _, g in ipairs(srv.groups or {}) do
				for _, c in ipairs(g.clients or {}) do
					clients[#clients + 1] = {
						id = c.id or "",
						name = c.host and c.host.name or "",
						ip = c.host and c.host.ip or "",
						latency = c.config and c.config.latency or 0,
						volume = c.config and c.config.volume and c.config.volume.percent or 0,
						muted = c.config and c.config.volume and c.config.volume.muted or false,
					}
				end
			end
		end
	end
	luci.http.prepare_content("application/json")
	luci.http.write_json({
		running = running, version = ver, source = cfg.source,
		port = cfg.port, http_port = cfg.http_port,
		codec = cfg.codec, buffer = cfg.buffer,
		clients = clients, streams = streams,
	})
end

function action_save()
	local sys = require "luci.sys"
	local cfg = read_conf()
	local port = luci.http.formvalue("port") or cfg.port
	local http_port = luci.http.formvalue("http_port") or cfg.http_port
	local codec = luci.http.formvalue("codec") or cfg.codec
	local buffer = luci.http.formvalue("buffer") or cfg.buffer
	if not port:match("^%d+$") or tonumber(port) < 1 or tonumber(port) > 65535 then port = cfg.port end
	if not http_port:match("^%d+$") or tonumber(http_port) < 1 or tonumber(http_port) > 65535 then http_port = cfg.http_port end
	if codec ~= "flac" and codec ~= "pcm" and codec ~= "ogg" and codec ~= "opus" then codec = "flac" end
	if not buffer:match("^%d+$") then buffer = cfg.buffer end
	local n = tonumber(buffer) or 1000
	if n < 100 then n = 100 end
	if n > 5000 then n = 5000 end
	cfg.port, cfg.http_port, cfg.codec, cfg.buffer = port, http_port, codec, tostring(n)
	write_conf(cfg)
	sys.exec("/etc/init.d/snapserver restart >/dev/null 2>&1")
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = true, port = port, http_port = http_port, codec = codec, buffer = tostring(n) })
end

function action_latency()
	local sys = require "luci.sys"
	local cfg = read_conf()
	local client = luci.http.formvalue("client") or ""
	local latency = tonumber(luci.http.formvalue("latency"))
	if not client:match("^[%w:_%-]+$") then
		luci.http.prepare_content("application/json")
		luci.http.write_json({ ok = false, error = "bad client" })
		return
	end
	if not latency or latency < 0 then latency = 0 end
	if latency > 5000 then latency = 5000 end
	local body = string.format('{"id":1,"jsonrpc":"2.0","method":"Client.SetLatency","params":{"id":"%s","latency":%d}}', client, math.floor(latency))
	local cmd = "curl -s --max-time 2 -H 'Content-Type: application/json' -d '" .. body:gsub("'", "'\\''") .. "' http://127.0.0.1:" .. cfg.http_port .. "/jsonrpc 2>/dev/null"
	local out = sys.exec(cmd) or ""
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = not out:find('"error"', 1, true), latency = math.floor(latency) })
end

function action_volume()
	local sys = require "luci.sys"
	local cfg = read_conf()
	local client = luci.http.formvalue("client") or ""
	local vol = tonumber(luci.http.formvalue("volume"))
	local muted = luci.http.formvalue("muted") == "1"
	if not client:match("^[%w:_%-]+$") then
		luci.http.prepare_content("application/json")
		luci.http.write_json({ ok = false, error = "bad client" })
		return
	end
	if not vol or vol < 0 then vol = 0 end
	if vol > 100 then vol = 100 end
	local body = string.format('{"id":1,"jsonrpc":"2.0","method":"Client.SetVolume","params":{"id":"%s","volume":{"percent":%d,"muted":%s}}}', client, math.floor(vol), muted and "true" or "false")
	local cmd = "curl -s --max-time 2 -H 'Content-Type: application/json' -d '" .. body:gsub("'", "'\\''") .. "' http://127.0.0.1:" .. cfg.http_port .. "/jsonrpc 2>/dev/null"
	local out = sys.exec(cmd) or ""
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = not out:find('"error"', 1, true), volume = math.floor(vol), muted = muted })
end

function action_ctl()
	local sys = require "luci.sys"
	local op = luci.http.formvalue("op") or "restart"
	if op ~= "start" and op ~= "stop" and op ~= "restart" then op = "restart" end
	sys.exec("/etc/init.d/snapserver " .. op .. " >/dev/null 2>&1")
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = true, op = op })
end
