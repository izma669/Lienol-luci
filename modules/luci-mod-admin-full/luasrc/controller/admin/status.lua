-- Copyright 2008 Steven Barth <steven@midlink.org>
-- Copyright 2011 Jo-Philipp Wich <jow@openwrt.org>
-- Licensed to the public under the Apache License 2.0.

module("luci.controller.admin.status", package.seeall)

function index()
	entry({"admin", "status"}, alias("admin", "status", "overview"), _("Status"), 20).index = true
	entry({"admin", "status", "overview"}, template("admin_status/index"), _("Overview"), 1)

	entry({"admin", "status", "iptables"}, template("admin_status/iptables"), _("Firewall"), 2).leaf = true
	entry({"admin", "status", "iptables_action"}, post("action_iptables")).leaf = true
	entry({"admin", "status", "free_memory_action"}, post("action_free_memory")).leaf = true
	
	entry({"admin", "status", "routes"}, template("admin_status/routes"), _("Routes"), 3)
	entry({"admin", "status", "syslog"}, call("action_syslog"), _("System Log"), 4)
	entry({"admin", "status", "dmesg"}, call("action_dmesg"), _("Kernel Log"), 5)
	entry({"admin", "status", "processes"}, cbi("admin_status/processes"), _("Processes"), 6)

	entry({"admin", "status", "realtime"}, alias("admin", "status", "realtime", "load"), _("Realtime Graphs"), 7)

	entry({"admin", "status", "realtime", "load"}, template("admin_status/load"), _("Load"), 1).leaf = true
	entry({"admin", "status", "realtime", "load_status"}, call("action_load")).leaf = true

	entry({"admin", "status", "realtime", "bandwidth"}, template("admin_status/bandwidth"), _("Traffic"), 2).leaf = true
	entry({"admin", "status", "realtime", "bandwidth_status"}, call("action_bandwidth")).leaf = true

	if nixio.fs.access("/etc/config/wireless") then
		entry({"admin", "status", "realtime", "wireless"}, template("admin_status/wireless"), _("Wireless"), 3).leaf = true
		entry({"admin", "status", "realtime", "wireless_status"}, call("action_wireless")).leaf = true
	end

	entry({"admin", "status", "realtime", "connections"}, template("admin_status/connections"), _("Connections"), 4).leaf = true
	entry({"admin", "status", "realtime", "connections_status"}, call("action_connections")).leaf = true

	entry({"admin", "status", "realtime", "ipspeed"}, template("admin_status/ipspeed"), _("IP 速率"), 5).leaf = true
	entry({"admin", "status", "realtime", "ipspeed_status"}, call("action_ipspeed")).leaf = true
	entry({"admin", "status", "realtime", "ipspeed_detail"}, call("action_ipspeed_detail")).leaf = true

	entry({"admin", "status", "realtime", "dnslog"}, template("admin_status/dnslog"), _("DNS 查询"), 6).leaf = true
	entry({"admin", "status", "realtime", "dnslog_status"}, call("action_dnslog")).leaf = true

	entry({"admin", "status", "nameinfo"}, call("action_nameinfo")).leaf = true
end

function action_syslog()
	local syslog = luci.sys.syslog()
	luci.template.render("admin_status/syslog", {syslog=syslog})
end

function action_dmesg()
	local dmesg = luci.sys.dmesg()
	luci.template.render("admin_status/dmesg", {dmesg=dmesg})
end

function action_iptables()
	if luci.http.formvalue("zero") then
		if luci.http.formvalue("family") == "6" then
			luci.util.exec("/usr/sbin/ip6tables -Z")
		else
			luci.util.exec("/usr/sbin/iptables -Z")
		end
	elseif luci.http.formvalue("restart") then
		luci.util.exec("/etc/init.d/firewall restart")
	end

	luci.http.redirect(luci.dispatcher.build_url("admin/status/iptables"))
end

function action_free_memory()
	if luci.http.formvalue("free") then
		luci.util.exec("/bin/sync")
		luci.util.exec("/bin/echo 3 > /proc/sys/vm/drop_caches")
	end

	luci.http.redirect(luci.dispatcher.build_url("admin/status"))
end

function action_bandwidth(iface)
	luci.http.prepare_content("application/json")

	local bwc = io.popen("luci-bwc -i %q 2>/dev/null" % iface)
	if bwc then
		luci.http.write("[")

		while true do
			local ln = bwc:read("*l")
			if not ln then break end
			luci.http.write(ln)
		end

		luci.http.write("]")
		bwc:close()
	end
end

function action_wireless(iface)
	luci.http.prepare_content("application/json")

	local bwc = io.popen("luci-bwc -r %q 2>/dev/null" % iface)
	if bwc then
		luci.http.write("[")

		while true do
			local ln = bwc:read("*l")
			if not ln then break end
			luci.http.write(ln)
		end

		luci.http.write("]")
		bwc:close()
	end
end

function action_load()
	luci.http.prepare_content("application/json")

	local bwc = io.popen("luci-bwc -l 2>/dev/null")
	if bwc then
		luci.http.write("[")

		while true do
			local ln = bwc:read("*l")
			if not ln then break end
			luci.http.write(ln)
		end

		luci.http.write("]")
		bwc:close()
	end
end

function action_connections()
	local sys = require "luci.sys"

	luci.http.prepare_content("application/json")

	luci.http.write("{ connections: ")
	luci.http.write_json(sys.net.conntrack())

	local bwc = io.popen("luci-bwc -c 2>/dev/null")
	if bwc then
		luci.http.write(", statistics: [")

		while true do
			local ln = bwc:read("*l")
			if not ln then break end
			luci.http.write(ln)
		end

		luci.http.write("]")
		bwc:close()
	end

	luci.http.write(" }")
end

function action_nameinfo(...)
	local util = require "luci.util"

	luci.http.prepare_content("application/json")
	luci.http.write_json(util.ubus("network.rrdns", "lookup", {
		addrs = { ... },
		timeout = 5000,
		limit = 1000
	}) or { })
end
function action_ipspeed_detail()
	local ip = luci.http.formvalue("ip") or ""
	local out = {}
	if ip:match("^%d+%.%d+%.%d+%.%d+$") then
		local pat = "src=" .. ip:gsub("%.", "%.") .. "%s"
		local pat2 = "dst=" .. ip:gsub("%.", "%.") .. "%s"
		local f = io.open("/proc/net/nf_conntrack", "r")
		if f then
			for line in f:lines() do
				if line:match("^ipv4") and (line:find(pat) or line:find(pat2)) then
					local proto = line:match("^ipv4%s+%d+%s+(%w+)") or "?"
					local state = line:match("%s([A-Z][A-Z_]+)%s+src=") or ""
					if line:find("%[UNREPLIED%]") then state = "UNREPLIED" end
					local srcs, dsts, sports, dports, bts = {}, {}, {}, {}, {}
					for k, v in line:gmatch("(%w+)=(%S+)") do
						if k == "src" then
							srcs[#srcs + 1] = v
						elseif k == "dst" then
							dsts[#dsts + 1] = v
						elseif k == "sport" then
							sports[#sports + 1] = v
						elseif k == "dport" then
							dports[#dports + 1] = v
						elseif k == "bytes" then
							bts[#bts + 1] = tonumber(v) or 0
						end
					end
					local a, b = srcs[1], dsts[1]
					local b1, b2 = bts[1] or 0, bts[2] or 0
					local remote, up, down
					if a == ip then
						remote = (b or "?") .. ":" .. (dports[1] or "?")
						up, down = b1, b2
					elseif b == ip then
						remote = (a or "?") .. ":" .. (sports[1] or "?")
						up, down = b2, b1
					else
						remote = nil
					end
					if remote then
						out[#out + 1] = { remote = remote, proto = proto, state = state, up = up, down = down }
					end
				end
			end
			f:close()
		end
	end
	table.sort(out, function(x, y) return (x.up + x.down) > (y.up + y.down) end)
	local res = {}
	for i = 1, math.min(#out, 300) do res[i] = out[i] end
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ip = ip, conns = res })
end

function host_macs()
	local map = {}
	local f = io.open("/proc/net/arp", "r")
	if f then
		for l in f:lines() do
			local ip, mac = l:match("^(%d+%.%d+%.%d+%.%d+)%s+%S+%s+%S+%s+(%S+)")
			if ip and mac and mac ~= "00:00:00:00:00:00" then
				map[ip] = string.upper(mac)
			end
		end
		f:close()
	end
	f = io.open("/tmp/dhcp.leases", "r")
	if f then
		for l in f:lines() do
			local mac, ip = l:match("^%S+ (%S+) (%S+)")
			if ip and mac and not map[ip] then
				map[ip] = string.upper(mac)
			end
		end
		f:close()
	end
	return map
end

function action_ipspeed()
	local sys = require "luci.sys"
	local jsonc = require "luci.jsonc"
	local fs = require "nixio.fs"

	local ipaddr = (sys.exec("uci -q get network.lan.ipaddr") or "192.168.0.1"):gsub("%s+$", "")
	local netmask = (sys.exec("uci -q get network.lan.netmask") or "255.255.255.0"):gsub("%s+$", "")

	local ipmod
	local ok, m = pcall(require, "luci.ip")
	if ok then ipmod = m end
	local net = nil
	if ipmod then
		local ok2, n = pcall(function() return ipmod.IPv4(ipaddr .. "/" .. netmask) end)
		if ok2 then net = n end
	end

	local function is_lan(a)
		if net and net.contains then
			local ok3, x = pcall(function() return net:contains(ipmod.IPv4(a)) end)
			if ok3 then return x end
		end
		return a:match("^192%.168%.") ~= nil
	end

	local bmap, pmap = {}, {}
	local tcpn, udpn, conns = {}, {}, {}

	local f = io.open("/proc/net/nf_conntrack", "r")
	if f then
		for line in f:lines() do
			if line:match("^ipv4 ") then
				local proto = line:match("^ipv4%s+%d+%s+(%w+)") or ""
				local srcs, dsts, bts, pks = {}, {}, {}, {}
				for k, v in line:gmatch("(%w+)=(%S+)") do
					if k == "src" then
						srcs[#srcs + 1] = v
					elseif k == "dst" then
						dsts[#dsts + 1] = v
					elseif k == "bytes" then
						bts[#bts + 1] = tonumber(v) or 0
					elseif k == "packets" then
						pks[#pks + 1] = tonumber(v) or 0
					end
				end
				if srcs[1] and dsts[1] then
					local a, b = srcs[1], dsts[1]
					local b1, b2 = bts[1] or 0, bts[2] or 0
					local p1, p2 = pks[1] or 0, pks[2] or 0
					local function add(ipx, bu, bd, pu, pd)
						local t = bmap[ipx] or { u = 0, d = 0 }
						t.u = t.u + bu
						t.d = t.d + bd
						bmap[ipx] = t
						local q = pmap[ipx] or { u = 0, d = 0 }
						q.u = q.u + pu
						q.d = q.d + pd
						pmap[ipx] = q
						conns[ipx] = (conns[ipx] or 0) + 1
						if proto == "tcp" then
							tcpn[ipx] = (tcpn[ipx] or 0) + 1
						elseif proto == "udp" then
							udpn[ipx] = (udpn[ipx] or 0) + 1
						end
					end
					if is_lan(a) then
						add(a, b1, b2, p1, p2)
					elseif is_lan(b) then
						add(b, b2, b1, p2, p1)
					end
				end
			end
		end
		f:close()
	end

	local statef = "/tmp/ipspeed.state"
	local now = os.time()
	local have_prev = fs.access(statef)
	local prevb, prevp, pt = {}, {}, now - 1
	if have_prev then
		local s = jsonc.parse(fs.readfile(statef) or "")
		if s and s.t and s.d then
			prevb = s.d
			prevp = s.p or {}
			pt = s.t
		end
	end
	local dt = now - pt
	if dt < 1 then dt = 1 end

	local names = host_names()
	local macs = host_macs()
	local knownf = "/tmp/ipspeed.known"
	local known = {}
	if fs.access(knownf) then
		local k = jsonc.parse(fs.readfile(knownf) or "")
		if type(k) == "table" then known = k end
	end

	local hosts = {}
	local active = {}
	local tu, td, tp, tc = 0, 0, 0, 0
	for ipx, cur in pairs(bmap) do
		local pb = prevb[ipx] or { u = 0, d = 0 }
		local du = (cur.u - (pb.u or 0)) / dt
		local dd = (cur.d - (pb.d or 0)) / dt
		local pp = prevp[ipx]
		local pu, pd = 0, 0
		if pp then
			local cp = pmap[ipx] or { u = 0, d = 0 }
			pu = math.max(0, (cp.u - (pp.u or 0)) / dt)
			pd = math.max(0, (cp.d - (pp.d or 0)) / dt)
		end
		if du < 0 then du = 0 end
		if dd < 0 then dd = 0 end
		local cn = conns[ipx] or 0
		local ctcp, cudp = tcpn[ipx] or 0, udpn[ipx] or 0
		local mc = macs[ipx] or (known[ipx] and known[ipx].mac) or ""
		if ipx ~= ipaddr and (du > 0 or dd > 0) then
			local nm = names[ipx] or (known[ipx] and known[ipx].name) or ""
			hosts[#hosts + 1] = { ip = ipx, up = math.floor(du), down = math.floor(dd),
				conns = cn, tcp = ctcp, udp = cudp, pps = math.floor(pu + pd), name = nm, mac = mc }
			active[ipx] = true
			known[ipx] = { name = nm, last = now, mac = mc }
			tu = tu + du
			td = td + dd
			tp = tp + pu + pd
			tc = tc + cn
		elseif ipx ~= ipaddr then
			local nm2 = names[ipx] or (known[ipx] and known[ipx].name) or ""
			hosts[#hosts + 1] = { ip = ipx, up = 0, down = 0, conns = cn,
				tcp = ctcp, udp = cudp, pps = 0, name = nm2, mac = mc, idle = true }
			active[ipx] = true
			known[ipx] = { name = nm2, last = now, mac = mc }
			tc = tc + cn
		end
	end

	for ipx, k in pairs(known) do
		if ipx ~= ipaddr and not active[ipx] then
			if (now - (k.last or 0)) <= 7 * 86400 then
				hosts[#hosts + 1] = { ip = ipx, up = 0, down = 0, conns = 0,
					tcp = 0, udp = 0, pps = 0, name = names[ipx] or k.name or "",
					mac = macs[ipx] or k.mac or "", idle = true }
			else
				known[ipx] = nil
			end
		end
	end

	table.sort(hosts, function(x, y) return (x.up + x.down) > (y.up + y.down) end)

	local kcount = 0
	for _ in pairs(known) do kcount = kcount + 1 end
	if kcount > 1000 then
		local arr = {}
		for ipx, k in pairs(known) do arr[#arr + 1] = { ip = ipx, last = k.last or 0 } end
		table.sort(arr, function(a, b) return a.last < b.last end)
		for i = 1, kcount - 1000 do known[arr[i].ip] = nil end
	end

	fs.writefile(statef, jsonc.stringify({ t = now, d = bmap, p = pmap }) or "")
	fs.writefile(knownf, jsonc.stringify(known) or "")

	local ct_count = tonumber(((fs.readfile("/proc/sys/net/netfilter/nf_conntrack_count") or ""):gsub("%s+$", ""))) or 0
	local ct_max = tonumber(((fs.readfile("/proc/sys/net/netfilter/nf_conntrack_max") or ""):gsub("%s+$", ""))) or 0

	if not have_prev then
		hosts = {}
		tu, td, tp, tc = 0, 0, 0, 0
	end

	luci.http.prepare_content("application/json")
	luci.http.write_json({
		hosts = hosts,
		total_up = math.floor(tu),
		total_down = math.floor(td),
		total_pps = math.floor(tp),
		total_conns = tc,
		ct_count = ct_count,
		ct_max = ct_max,
		interval = dt
	})
end








local DNSLOG_FILE = "/tmp/dnsqueries.log"
local DNSLOG_PID = "/var/run/dnsqueries.pid"

function host_names()
	local map = {}
	local f = io.open("/tmp/dhcp.leases", "r")
	if f then
		for l in f:lines() do
			local ip, name = l:match("^%S+ %S+ (%S+) (%S+)")
			if ip and name and name ~= "*" then
				map[ip] = name
			end
		end
		f:close()
	end
	return map
end

local function dnslog_enabled()
	return require("luci.sys").call("uci -q get dhcp.@dnsmasq[0].logqueries | grep -q '^1$'") == 0
end

local function dnslog_running()
	return require("luci.sys").call("start-stop-daemon -K -q -t -p " .. DNSLOG_PID) == 0
end

local function dnslog_trim()
	local fs = require "nixio.fs"
	local st = fs.stat(DNSLOG_FILE)
	if not st or not st.size or st.size <= 1048576 then return end
	local data = require("luci.sys").exec("tail -c 262144 " .. DNSLOG_FILE .. " 2>/dev/null") or ""
	fs.writefile(DNSLOG_FILE, data)
end

local DNSLOG_DEADLINE = "/tmp/dnslog.deadline"

local function dnslog_disable()
	local sys = require "luci.sys"
	local fs = require "nixio.fs"
	sys.call("start-stop-daemon -K -q -p " .. DNSLOG_PID .. " -s TERM 2>/dev/null; rm -f " .. DNSLOG_PID)
	sys.call("uci -q delete dhcp.@dnsmasq[0].logqueries; uci commit dhcp; /etc/init.d/dnsmasq restart >/dev/null 2>&1")
	fs.remove(DNSLOG_DEADLINE)
end

local function dnslog_remain()
	local fs = require "nixio.fs"
	local dl = tonumber(((fs.readfile(DNSLOG_DEADLINE) or ""):gsub("%s+$", ""))) or 0
	if dl <= 0 then return 0 end
	local r = dl - os.time()
	if r < 0 then r = 0 end
	return r
end

function action_dnslog()
	local sys = require "luci.sys"
	local fs = require "nixio.fs"
	local mode = luci.http.formvalue("enabled")
	local mins = tonumber(luci.http.formvalue("minutes") or "") or 5
	if mins < 1 then mins = 1 end
	if mins > 120 then mins = 120 end

	local auto_stopped = false
	if mode ~= nil then
		if mode == "1" then
			sys.call("uci set dhcp.@dnsmasq[0].logqueries=1; uci commit dhcp; /etc/init.d/dnsmasq restart >/dev/null 2>&1")
			sys.call("start-stop-daemon -K -q -p " .. DNSLOG_PID .. " -s TERM 2>/dev/null; rm -f " .. DNSLOG_PID)
			sys.call("start-stop-daemon -S -q -b -x /sbin/logread -- -f -e 'query\\[' -F " .. DNSLOG_FILE .. " -p " .. DNSLOG_PID)
			fs.writefile(DNSLOG_DEADLINE, tostring(os.time() + mins * 60))
		else
			dnslog_disable()
		end
	elseif dnslog_enabled() then
		local rem = dnslog_remain()
		if rem <= 0 then
			dnslog_disable()
			auto_stopped = true
		end
	end

	dnslog_trim()

	local names = host_names()
	local items = {}
	if fs.access(DNSLOG_FILE) then
		local data = sys.exec("tail -c 262144 " .. DNSLOG_FILE .. " 2>/dev/null") or ""
		for t, typ, dom, cli in data:gmatch("(%d%d:%d%d:%d%d)[^\n]-query%[(%w+)%] (%S+) from (%S+)") do
			if typ ~= "PTR" and cli ~= "127.0.0.1" then
				items[#items + 1] = { time = t, type = typ, domain = dom, client = cli, name = names[cli] or "" }
				if #items > 1000 then
					table.remove(items, 1)
				end
			end
		end
	end

	local out = {}
	for i = #items, 1, -1 do
		out[#out + 1] = items[i]
	end

	luci.http.prepare_content("application/json")
	luci.http.write_json({
		enabled = dnslog_enabled(),
		running = dnslog_running(),
		remain = dnslog_enabled() and dnslog_remain() or 0,
		auto_stopped = auto_stopped,
		lines = out
	})
end




