module("luci.controller.admin.snapcast", package.seeall)

function index()
	entry({"admin", "services", "snapcast"}, template("snapcast"), _("Snapcast"), 60).dependent = false
	entry({"admin", "services", "snapcast", "status"}, call("action_status")).leaf = true
	entry({"admin", "services", "snapcast", "save"}, call("action_save")).leaf = true
	entry({"admin", "services", "snapcast", "latency"}, call("action_latency")).leaf = true
	entry({"admin", "services", "snapcast", "volume"}, call("action_volume")).leaf = true
	entry({"admin", "services", "snapcast", "pingclient"}, call("action_pingclient")).leaf = true
	entry({"admin", "services", "snapcast", "ctl"}, call("action_ctl")).leaf = true
	entry({"admin", "services", "snapcast", "fifo"}, call("action_fifo")).leaf = true
	entry({"admin", "services", "snapcast", "code"}, call("action_code")).leaf = true
end

local function parse_source(value)
	local base, query = value:match("^([^?]+)%?(.*)$")
	if not base then base, query = value, "" end
	local path = base:gsub("^pipe://", "")
	local params = {}
	for k, v in query:gmatch("([^&=]+)=([^&]*)") do
		params[k] = v
	end
	local name = params.name or path:match("([^/]+)$") or "camilla"
	local fmt = params.sampleformat or "44100:16:2"
	local codec = params.codec or "pcm"
	return { name = name, path = path, format = fmt, codec = codec }
end

local function stream_uri(s)
	local path = s.path or ""
	path = path:gsub("^pipe://", "")
	if path:sub(1, 1) ~= "/" then path = "/" .. path end
	return string.format("pipe://%s?name=%s&sampleformat=%s&codec=%s",
		path, s.name or "camilla", s.format or "44100:16:2", s.codec or "pcm")
end

local function read_conf()
	local fs = require "nixio.fs"
	local txt = fs.readfile("/etc/snapserver.conf") or ""
	local cfg = { port = "1704", http_port = "1780", source = "pipe:///tmp/snapfifo?name=camilla", codec = "pcm", buffer = "100", sampleformat = "44100:16:2", streams = {} }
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
					if k == "source" then
						cfg.source = v
						cfg.streams[#cfg.streams + 1] = parse_source(v)
					end
					if k == "codec" then cfg.codec = v end
					if k == "buffer" then cfg.buffer = v end
					if k == "sampleformat" then cfg.sampleformat = v end
				end
			end
		end
	end
	if #cfg.streams == 0 then cfg.streams[1] = parse_source(cfg.source) end
	return cfg
end

local function write_conf(cfg)
	local fs = require "nixio.fs"
	local srcs = {}
	for _, s in ipairs(cfg.streams or {}) do
		if s.name and s.path and s.name ~= "" and s.path ~= "" then
			srcs[#srcs + 1] = "source = " .. stream_uri(s)
		end
	end
	if #srcs == 0 then srcs[1] = "source = pipe:///tmp/snapfifo?name=camilla&sampleformat=44100:16:2&codec=pcm" end
	local sf = cfg.sampleformat ~= "" and cfg.sampleformat or "44100:16:2"
	local txt = string.format([[[server]
host = 0.0.0.0
port = %s

[http]
enabled = true
port = %s
doc_root = /usr/share/snapserver/snapweb/

[stream]
%s
sampleformat = %s
codec = %s
buffer = %s

[logging]
filter = *:info,ControlServer:fatal
]], cfg.port, cfg.http_port, table.concat(srcs, "\n"), sf, cfg.codec, cfg.buffer)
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
						version = c.snapclient and c.snapclient.version or "",
						os = c.host and c.host.os or "",
						latency = c.config and c.config.latency or 0,
						volume = c.config and c.config.volume and c.config.volume.percent or 0,
						muted = c.config and c.config.volume and c.config.volume.muted or false,
					}
				end
			end
		end
	end
	luci.http.prepare_content("application/json")
	local owntone_state = (sys.exec("curl -s --max-time 2 http://127.0.0.1:3689/api/player 2>/dev/null | jsonfilter -e '@.state' 2>/dev/null") or ""):gsub("%s+$", "")
	local fifo_selected = (sys.exec("curl -s --max-time 2 http://127.0.0.1:3689/api/outputs 2>/dev/null | tr '}' '\\n' | grep '\"type\": \"fifo\"' | grep -o '\"selected\": [a-z]*' | sed 's/.*: //' | head -n 1") or ""):gsub("%s+$", "")
	luci.http.write_json({
		running = running, version = ver, source = cfg.source,
		port = cfg.port, http_port = cfg.http_port,
		codec = cfg.codec, buffer = cfg.buffer,
		clients = clients, streams = streams,
		config_streams = cfg.streams,
		owntone = owntone_state,
		fifo_selected = fifo_selected,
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
	local streams_raw = luci.http.formvalue("streams")
	if streams_raw and streams_raw ~= "" then
		local jsonc = require "luci.jsonc"
		local ok, list = pcall(jsonc.parse, streams_raw)
		if ok and type(list) == "table" then
			local streams, seen = {}, {}
			for _, s in ipairs(list) do
				local name = tostring(s.name or ""):gsub("%s+", "")
				local path = tostring(s.path or ""):gsub("%s+", "")
				local fmt = tostring(s.format or "44100:16:2")
				local scodec = tostring(s.codec or "pcm")
				path = path:gsub("^pipe://", "")
				if name:match("^[%w_-]+$") and path:match("^/") and not seen[name]
					and (fmt == "44100:16:2" or fmt == "48000:16:2" or fmt == "96000:16:2")
					and (scodec == "pcm" or scodec == "flac" or scodec == "ogg" or scodec == "opus") then
					seen[name] = true
					streams[#streams + 1] = { name = name, path = path, format = fmt, codec = scodec }
				end
			end
			if #streams > 0 then cfg.streams = streams end
		end
	end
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

function action_pingclient()
	local ip = luci.http.formvalue("ip") or ""
	if not ip:match("^%d+%.%d+%.%d+%.%d+$") then
		luci.http.prepare_content("application/json")
		luci.http.write_json({ ok = false, rtt = "-", loss = "-" })
		return
	end
	local out = luci.sys.exec("ping -c 1 -W 1 " .. ip .. " 2>/dev/null") or ""
	local rtt = out:match("time=([%d%.]+)") or "-"
	local loss = out:match("(%d+)%% packet loss") or "100"
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = rtt ~= "-", rtt = rtt, loss = loss, ip = ip })
end

function action_ctl()
	local sys = require "luci.sys"
	local op = luci.http.formvalue("op") or "restart"
	if op ~= "start" and op ~= "stop" and op ~= "restart" then op = "restart" end
	sys.exec("/etc/init.d/snapserver " .. op .. " >/dev/null 2>&1")
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = true, op = op })
end
function action_fifo()
	local sys = require "luci.sys"
	local op = luci.http.formvalue("op") or "select"
	if op == "select" then
		sys.exec("[ -x /usr/bin/owntone-select-fifo.sh ] && /usr/bin/owntone-select-fifo.sh >/dev/null 2>&1")
	elseif op == "restart" then
		sys.exec("/etc/init.d/owntone restart >/dev/null 2>&1")
	end
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = true, op = op })
end

function action_code()
	local fs = require "nixio.fs"
	local code = fs.readfile("/usr/bin/snapstream-detect.sh") or ""
	luci.http.prepare_content("application/json")
	luci.http.write_json({ code = code })
end