module("luci.controller.admin.snapcast", package.seeall)

function index()
	entry({"admin", "services", "snapcast"}, template("snapcast"), _("Snapcast"), 60).dependent = false
	entry({"admin", "services", "snapcast", "status"}, call("action_status")).leaf = true
	entry({"admin", "services", "snapcast", "ctl"}, call("action_ctl")).leaf = true
end

local function read_conf()
	local fs = require "nixio.fs"
	local txt = fs.readfile("/etc/snapserver.conf") or ""
	local src = txt:match("source%s*=%s*([^\r\n]+)") or ""
	local port = txt:match("port%s*=%s*(%d+)") or "1704"
	local http = txt:match("port%s*=%s*(%d+)%s*\n%[stream%]") or "1780"
	return src, port, http
end

local function rpc_status()
	local sys = require "luci.sys"
	local body = '{"id":1,"jsonrpc":"2.0","method":"Server.GetStatus"}'
	local cmd = "curl -s --max-time 2 -H 'Content-Type: application/json' -d '" .. body:gsub("'", "'\\''") .. "' http://127.0.0.1:1780/jsonrpc 2>/dev/null"
	return sys.exec(cmd) or ""
end

function action_status()
	local sys = require "luci.sys"
	local jsonc = require "luci.jsonc"
	local running = sys.call("pidof snapserver >/dev/null 2>&1") == 0
	local ver = (sys.exec("snapserver --version 2>/dev/null | head -n 1") or ""):gsub("%s+$", "")
	local src, port, http = read_conf()
	local clients = {}
	local streams = {}
	local raw = rpc_status()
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
	luci.http.write_json({ running = running, version = ver, source = src, port = port, http_port = http, clients = clients, streams = streams })
end

function action_ctl()
	local sys = require "luci.sys"
	local op = luci.http.formvalue("op") or "restart"
	if op ~= "start" and op ~= "stop" and op ~= "restart" then op = "restart" end
	sys.exec("/etc/init.d/snapserver " .. op .. " >/dev/null 2>&1")
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = true, op = op })
end
