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
	entry({"admin", "status", "realtime", "geo_update"}, call("action_geo_update")).leaf = true
	entry({"admin", "status", "realtime", "geo_names"}, call("action_geo_names")).leaf = true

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
local GEO_DB = "/mnt/mmcblk0p1/geo/ip2region_v4.xdb"
local GEO_CACHE_FILE = "/tmp/geo.cache"
local GEO_CACHE = nil
local GEO_CACHE_DIRTY = false

local function geo_ip2n(ip)
	local a, b, c, d = ip:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
	if not a then return nil end
	return a * 16777216 + b * 65536 + c * 256 + d
end

local function geo_le32(s, i)
	local a, b, c, d = s:byte(i, i + 3)
	if not d then return nil end
	return a + b * 256 + c * 65536 + d * 16777216
end

local function geo_le16(s, i)
	local a, b = s:byte(i, i + 1)
	if not b then return nil end
	return a + b * 256
end

local function geo_u32(f, off)
	f:seek("set", off)
	local s = f:read(4)
	if not s or #s < 4 then return nil end
	return geo_le32(s, 1)
end

function geo_lookup(ip)
	local n = geo_ip2n(ip)
	if not n then return nil end
	if ip:match("^10%.") or ip:match("^192%.168%.") or ip:match("^172%.1[6-9]%.")
		or ip:match("^172%.2[0-9]%.") or ip:match("^172%.3[01]%.") or ip:match("^127%.") then
		return "局域网"
	end
	local f = io.open(GEO_DB, "rb")
	if not f then return nil end
	local il0 = math.floor(n / 16777216) % 256
	local il1 = math.floor(n / 65536) % 256
	local idx = il0 * 256 * 8 + il1 * 8
	local sp = geo_u32(f, 256 + idx)
	local ep = geo_u32(f, 256 + idx + 4)
	if not sp or not ep or ep <= sp then
		f:close()
		return nil
	end
	local lt, rt = 0, math.floor((ep - sp) / 14) - 1
	local data = nil
	while lt <= rt do
		local mid = math.floor((lt + rt) / 2)
		f:seek("set", sp + mid * 14)
		local seg = f:read(14)
		if not seg or #seg < 14 then break end
		local sip = geo_le32(seg, 1)
		local eip = geo_le32(seg, 5)
		local dlen = geo_le16(seg, 9)
		local dptr = geo_le32(seg, 11)
		if n < sip then
			rt = mid - 1
		elseif n > eip then
			lt = mid + 1
		else
			f:seek("set", dptr)
			data = f:read(dlen)
			break
		end
	end
	f:close()
	return data
end

function geo_display(ip)
	if not GEO_CACHE then
		GEO_CACHE = {}
		local fs = require "nixio.fs"
		local jsonc = require "luci.jsonc"
		if fs.access(GEO_CACHE_FILE) then
			local c = jsonc.parse(fs.readfile(GEO_CACHE_FILE) or "")
			if type(c) == "table" then GEO_CACHE = c end
		end
	end
	local hit = GEO_CACHE[ip]
	if hit then return hit end

	local raw = geo_lookup(ip)
	if not raw or raw == "" then
		GEO_CACHE[ip] = "未知"
		GEO_DIRTY = true
		return "未知"
	end
	local f1, f2, f3, f4 = raw:match("^([^|]*)|([^|]*)|([^|]*)|([^|]*)")
	local out
	if f1 == "中国" then
		if f2 and f2 ~= "0" and f3 and f3 ~= "0" and f2 ~= f3 then
			out = f2 .. " " .. f3
		elseif f2 and f2 ~= "0" then
			out = f2
		else
			out = "中国"
		end
		if f4 and f4 ~= "0" and f4 ~= "" then out = out .. " " .. f4 end
	elseif f1 == "Reserved" then
		out = "保留地址"
	elseif f1 and f1 ~= "0" then
		out = f1
		if f3 and f3 ~= "0" and f3 ~= "" then out = out .. " " .. f3 end
		if f4 and f4 ~= "0" and f4 ~= "" and f4 ~= "Reserved" then out = out .. " " .. f4 end
	else
		out = "未知"
	end
	GEO_CACHE[ip] = out
	GEO_CACHE_DIRTY = true
	return out
end

function geo_cache_save()
	if not GEO_CACHE_DIRTY then return end
	local fs = require "nixio.fs"
	local jsonc = require "luci.jsonc"
	fs.writefile(GEO_CACHE_FILE, jsonc.stringify(GEO_CACHE) or "")
	GEO_CACHE_DIRTY = false
end

function action_ipspeed_detail()
	local ip = luci.http.formvalue("ip") or ""
	local ip6 = luci.http.formvalue("ip6") or ""
	local out = {}
	local ips = {}
	for _, x in ipairs({ ip, ip6 }) do
		if x:match("^%d+%.%d+%.%d+%.%d+$") or (x:find(":") and x:match("^[%x:]+$")) then
			ips[x] = true
		end
	end
	if next(ips) then
		local f = io.open("/proc/net/nf_conntrack", "r")
		if f then
			for line in f:lines() do
				local hit = false
				for x in pairs(ips) do
					if line:find("src=" .. x .. " ", 1, true) or line:find("dst=" .. x .. " ", 1, true) then hit = true break end
				end
				if hit and (line:match("^ipv4") or line:match("^ipv6")) then
					local proto = line:match("^ipv[46]%s+%d+%s+(%w+)") or "?"
					local state = line:match("%s([A-Z][A-Z_]+)%s+src=") or ""
					if line:find("%[UNREPLIED%]") then state = "UNREPLIED" end
					local srcs, dsts, sports, dports, bts, tps, cds = {}, {}, {}, {}, {}, {}, {}
					for k, v in line:gmatch("(%w+)=(%S+)") do
						if k == "src" then
							srcs[#srcs + 1] = v
						elseif k == "dst" then
							dsts[#dsts + 1] = v
						elseif k == "sport" then
							sports[#sports + 1] = v
						elseif k == "dport" then
							dports[#dports + 1] = v
						elseif k == "type" then
							tps[#tps + 1] = v
						elseif k == "code" then
							cds[#cds + 1] = v
						elseif k == "bytes" then
							bts[#bts + 1] = tonumber(v) or 0
						end
					end
					local a, b = srcs[1], dsts[1]
					local b1, b2 = bts[1] or 0, bts[2] or 0
					local remote, rip, rport, up, down, dir, role
					if ips[a] then
						remote = (b or "?") .. ":" .. (dports[1] or "?")
						rip = b
						rport = dports[1]
						up, down = b1, b2
						dir, role = "out", "目的"
					elseif ips[b] then
						remote = (a or "?") .. ":" .. (sports[1] or "?")
						rip = a
						rport = sports[1]
						up, down = b2, b1
						dir, role = "in", "源"
					else
						remote = nil
					end
					local icmpinfo, service = "", ""
					if proto == "icmp" or proto == "icmpv6" then
						rport = nil
						local t1 = tps[1]
						local c1 = cds[1] or "0"
						icmpinfo = (t1 or "?") .. "/" .. c1
						remote = rip
						service = icmp_name(proto, t1, c1)
					else
						service = (rport and speed_port_name(rport)) or ""
						if remote and rip and rip:find(":") then
							remote = "[" .. rip .. "]:" .. (rport or "?")
						end
					end
					if remote then
						out[#out + 1] = {
							remote = remote,
							rip = rip,
							rport = rport,
							icmp = icmpinfo,
							service = service,
							proto = proto,
							state = state,
							state_cn = speed_state_name(state),
							up = up,
							down = down,
							dir = dir,
							role = role,
							loc = (rip and (rip:find(":") and "IPv6" or geo_display(rip))) or ""
						}
					end
				end
			end
			f:close()
		end
	end
	table.sort(out, function(x, y) return (x.up + x.down) > (y.up + y.down) end)
	local res = {}
	for i = 1, math.min(#out, 2000) do res[i] = out[i] end
	geo_cache_save()

	local names = host_names()
	local hname = (ip ~= "" and names[ip]) or (ip6 ~= "" and names[ip6]) or ""
	if hname == "" then
		local fs = require "nixio.fs"
		local jsonc = require "luci.jsonc"
		local knownf = "/tmp/ipspeed.known"
		if fs.access(knownf) then
			local k = jsonc.parse(fs.readfile(knownf) or "")
			if type(k) == "table" then
				if ip ~= "" and k[ip] and k[ip].name and k[ip].name ~= "" then
					hname = k[ip].name
				elseif ip6 ~= "" and k[ip6] and k[ip6].name and k[ip6].name ~= "" then
					hname = k[ip6].name
				end
			end
		end
	end

	luci.http.prepare_content("application/json")
	luci.http.write_json({ ip = ip, ip6 = ip6, name = hname, conns = res })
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

function norm6(a)
	if not a or not a:find(":") then return a end
	a = a:lower():gsub("%%.*$", "")
	local p = {}
	for part in a:gmatch("[^:]+") do p[#p + 1] = part end
	if a:find("::", 1, true) then
		local head = a:match("^(.-)::") or ""
		local hc = 0
		for _ in head:gmatch("[^:]+") do hc = hc + 1 end
		local out = {}
		for i = 1, hc do out[#out + 1] = p[i] end
		for _ = 1, 8 - #p do out[#out + 1] = "0" end
		for i = hc + 1, #p do out[#out + 1] = p[i] end
		p = out
	end
	for i = 1, #p do p[i] = string.format("%04x", tonumber(p[i], 16) or 0) end
	return table.concat(p, ":")
end

function host_macs6()
	local map = {}
	local p = io.popen("ip -6 neigh show 2>/dev/null")
	if p then
		for l in p:lines() do
			local ip, mac = l:match("^(%x[%x:]+)%s+.*lladdr%s+(%x%x:%x%x:%x%x:%x%x:%x%x:%x%x)")
			if ip and mac and not ip:match("^[fF][eE]80:") then
				map[norm6(ip)] = string.upper(mac)
			end
		end
		p:close()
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
	local macs6 = host_macs6()

	local function is_real_v6(a)
		if not a:find(":") then return true end
		if a == "::1" then return false end
		if a:match("^[fF][eE]80:") then return false end
		if a:match("^[fF][fF]") then return false end
		return true
	end

	local function is_lan(a)
		if a:find(":") then
			return macs6[norm6(a)] ~= nil or a:match("^[fF][cCdD]") ~= nil or a:match("^[fF][eE]80:") ~= nil or a == "::1"
		end
		if net and net.contains then
			local ok3, x = pcall(function() return net:contains(ipmod.IPv4(a)) end)
			if ok3 then return x end
		end
		return a:match("^192%.168%.") ~= nil
	end

	local bmap, pmap = {}, {}
	local tcpn, udpn, icmpn, conns = {}, {}, {}, {}

	local f = io.open("/proc/net/nf_conntrack", "r")
	if f then
		for line in f:lines() do
			if line:match("^ipv4 ") or line:match("^ipv6 ") then
				local proto = line:match("^ipv[46]%s+%d+%s+(%w+)") or ""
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
						elseif proto == "icmp" or proto == "icmpv6" then
							icmpn[ipx] = (icmpn[ipx] or 0) + 1
						end
					end
					if is_lan(a) and is_real_v6(a) then
						add(a, b1, b2, p1, p2)
					elseif is_lan(b) and is_real_v6(b) then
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
	for ipx in pairs(known) do
		if ipx:find(":") and (ipx:match("^[fF][eE]80:") or ipx:match("^[fF][fF]") or ipx == "::1") then
			known[ipx] = nil
		end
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
		local mc = macs[ipx] or macs6[norm6(ipx)] or (known[ipx] and known[ipx].mac) or ""
		if ipx ~= ipaddr and (du > 0 or dd > 0) then
			local nm = names[ipx] or (known[ipx] and known[ipx].name) or ""
			hosts[#hosts + 1] = { ip = ipx, up = math.floor(du), down = math.floor(dd),
				conns = cn, tcp = ctcp, udp = cudp, icmp = icmpn[ipx] or 0, pps = math.floor(pu + pd), name = nm, mac = mc }
			active[ipx] = true
			known[ipx] = { name = nm, last = now, mac = mc }
			tu = tu + du
			td = td + dd
			tp = tp + pu + pd
			tc = tc + cn
		elseif ipx ~= ipaddr then
			local nm2 = names[ipx] or (known[ipx] and known[ipx].name) or ""
			hosts[#hosts + 1] = { ip = ipx, up = 0, down = 0, conns = cn,
				tcp = ctcp, udp = cudp, icmp = icmpn[ipx] or 0, pps = 0, name = nm2, mac = mc, idle = true }
			active[ipx] = true
			known[ipx] = { name = nm2, last = now, mac = mc }
			tc = tc + cn
		end
	end

	for ipx, k in pairs(known) do
		if ipx ~= ipaddr and not active[ipx] then
			if (now - (k.last or 0)) <= 7 * 86400 then
				hosts[#hosts + 1] = { ip = ipx, up = 0, down = 0, conns = 0,
					tcp = 0, udp = 0, icmp = 0, pps = 0, name = names[ipx] or k.name or "",
					mac = macs[ipx] or macs6[norm6(ipx)] or k.mac or "", idle = true }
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

	-- 合并同一 MAC 的 IPv4/IPv6 为一行
	local merged, order = {}, {}
	for _, h in ipairs(hosts) do
		local key = (h.mac and h.mac ~= "") and h.mac or h.ip
		local m = merged[key]
		if not m then
			m = { ipv4 = "", ipv6 = "", mac = h.mac or "", name = "", up = 0, down = 0,
				conns = 0, tcp = 0, udp = 0, icmp = 0, pps = 0, idle = true }
			merged[key] = m
			order[#order + 1] = m
		end
		if h.ip:find(":") then
			if m.ipv6 == "" or (m.ipv6:match("^[fF][eE]80:") and not h.ip:match("^[fF][eE]80:")) then
				m.ipv6 = h.ip
			end
		else
			m.ipv4 = h.ip
		end
		if m.name == "" and h.name and h.name ~= "" then m.name = h.name end
		m.up = m.up + (h.up or 0)
		m.down = m.down + (h.down or 0)
		m.conns = m.conns + (h.conns or 0)
		m.tcp = m.tcp + (h.tcp or 0)
		m.udp = m.udp + (h.udp or 0)
		m.icmp = m.icmp + (h.icmp or 0)
		m.pps = m.pps + (h.pps or 0)
		if not h.idle then m.idle = false end
	end
	hosts = {}
	for _, m in ipairs(order) do
		m.ip = (m.ipv4 ~= "" and m.ipv4) or m.ipv6
		hosts[#hosts + 1] = m
	end
	table.sort(hosts, function(x, y) return (x.up + x.down) > (y.up + y.down) end)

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
	local function add(ip, name)
		name = (name or ""):gsub("^%s+", ""):gsub("%s+$", "")
		if ip and ip ~= "" and name ~= "" and name ~= "*" then
			map[ip] = name
		end
	end

	-- DHCP 租约
	local f = io.open("/tmp/dhcp.leases", "r")
	if f then
		for l in f:lines() do
			local ip, name = l:match("^%S+ %S+ (%S+) (%S+)")
			if ip then add(ip, name) end
		end
		f:close()
	end

	-- dnsmasq/odhcpd 的 hosts 文件
	local fs = require "nixio.fs"
	for _, path in ipairs({ "/tmp/hosts", "/tmp/hosts/odhcpd" }) do
		local st = fs.stat(path)
		if st and st.type == "reg" then
			local h = io.open(path, "r")
			if h then
				for l in h:lines() do
					local ip, name = l:match("^%s*([%w:%.]+)%s+(%S+)")
					if ip and name then add(ip, name) end
				end
				h:close()
			end
		end
	end

	-- /etc/hosts
	local h = io.open("/etc/hosts", "r")
	if h then
		for l in h:lines() do
			local ip, name = l:match("^%s*([%w:%.]+)%s+(%S+)")
			if ip and name then add(ip, name) end
		end
		h:close()
	end

	-- /etc/config/dhcp 里的静态主机（config host）
	local c = io.open("/etc/config/dhcp", "r")
	if c then
		local cur = {}
		local function flush()
			if cur.ip and cur.name then add(cur.ip, cur.name) end
			cur = {}
		end
		for l in c:lines() do
			if l:match("^%s*config%s+host") then
				flush()
			else
				local k, v = l:match("^%s*option%s+(%w+)%s+'([^']*)'")
				if k then cur[k] = v end
			end
		end
		flush()
		c:close()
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




function geo_cache_reset()
	GEO_CACHE = nil
	GEO_CACHE_DIRTY = false
	local fs = require "nixio.fs"
	fs.remove(GEO_CACHE_FILE)
end

function action_geo_update()
	local sys = require "luci.sys"
	local fs = require "nixio.fs"
	local do_upd = (luci.http.formvalue("update") == "1")
	local out = { db = GEO_DB }

	if do_upd then
		local tmp = GEO_DB .. ".new"
		local url = "https://raw.githubusercontent.com/lionsoul2014/ip2region/master/data/ip2region_v4.xdb"
		sys.call("curl -sL --max-time 300 -o '" .. tmp .. "' '" .. url .. "'")
		local st = fs.stat(tmp)
		if st and st.size and st.size > 5000000 then
			os.rename(tmp, GEO_DB)
			geo_cache_reset()
			out.ok = true
		else
			if st then fs.remove(tmp) end
			out.ok = false
			out.error = "下载失败或文件不完整"
		end
	end

	local st = fs.stat(GEO_DB)
	out.size = (st and st.size) or 0
	out.time = os.date("%Y-%m-%d %H:%M")
	luci.http.prepare_content("application/json")
	luci.http.write_json(out)
end
local GEO_COUNTRY = {
	["United States"] = "美国", ["US"] = "美国",
	["China"] = "中国", ["CN"] = "中国",
	["Japan"] = "日本", ["JP"] = "日本",
	["South Korea"] = "韩国", ["Korea"] = "韩国", ["KR"] = "韩国",
	["Singapore"] = "新加坡", ["SG"] = "新加坡",
	["Hong Kong"] = "中国香港", ["HK"] = "中国香港",
	["Taiwan"] = "中国台湾", ["TW"] = "中国台湾",
	["Macau"] = "中国澳门", ["MO"] = "中国澳门",
	["Germany"] = "德国", ["DE"] = "德国",
	["United Kingdom"] = "英国", ["GB"] = "英国",
	["France"] = "法国", ["FR"] = "法国",
	["Netherlands"] = "荷兰", ["NL"] = "荷兰",
	["Canada"] = "加拿大", ["CA"] = "加拿大",
	["Australia"] = "澳大利亚", ["AU"] = "澳大利亚",
	["Russia"] = "俄罗斯", ["RU"] = "俄罗斯",
	["India"] = "印度", ["IN"] = "印度",
	["Brazil"] = "巴西", ["BR"] = "巴西",
	["Italy"] = "意大利", ["IT"] = "意大利",
	["Spain"] = "西班牙", ["ES"] = "西班牙",
	["Sweden"] = "瑞典", ["SE"] = "瑞典",
	["Switzerland"] = "瑞士", ["CH"] = "瑞士",
	["Norway"] = "挪威", ["NO"] = "挪威",
	["Denmark"] = "丹麦", ["DK"] = "丹麦",
	["Finland"] = "芬兰", ["FI"] = "芬兰",
	["Poland"] = "波兰", ["PL"] = "波兰",
	["Ireland"] = "爱尔兰", ["IE"] = "爱尔兰",
	["Belgium"] = "比利时", ["BE"] = "比利时",
	["Austria"] = "奥地利", ["AT"] = "奥地利",
	["Czechia"] = "捷克", ["CZ"] = "捷克",
	["Turkey"] = "土耳其", ["TR"] = "土耳其",
	["Israel"] = "以色列", ["IL"] = "以色列",
	["United Arab Emirates"] = "阿联酋", ["AE"] = "阿联酋",
	["Saudi Arabia"] = "沙特阿拉伯", ["SA"] = "沙特阿拉伯",
	["Egypt"] = "埃及", ["EG"] = "埃及",
	["South Africa"] = "南非", ["ZA"] = "南非",
	["Nigeria"] = "尼日利亚", ["NG"] = "尼日利亚",
	["Mexico"] = "墨西哥", ["MX"] = "墨西哥",
	["Argentina"] = "阿根廷", ["AR"] = "阿根廷",
	["Chile"] = "智利", ["CL"] = "智利",
	["Colombia"] = "哥伦比亚", ["CO"] = "哥伦比亚",
	["Peru"] = "秘鲁", ["PE"] = "秘鲁",
	["New Zealand"] = "新西兰", ["NZ"] = "新西兰",
	["Thailand"] = "泰国", ["TH"] = "泰国",
	["Vietnam"] = "越南", ["VN"] = "越南",
	["Malaysia"] = "马来西亚", ["MY"] = "马来西亚",
	["Indonesia"] = "印度尼西亚", ["ID"] = "印度尼西亚",
	["Philippines"] = "菲律宾", ["PH"] = "菲律宾",
	["Pakistan"] = "巴基斯坦", ["PK"] = "巴基斯坦",
	["Bangladesh"] = "孟加拉国", ["BD"] = "孟加拉国",
	["Ukraine"] = "乌克兰", ["UA"] = "乌克兰",
	["Romania"] = "罗马尼亚", ["RO"] = "罗马尼亚",
	["Greece"] = "希腊", ["GR"] = "希腊",
	["Portugal"] = "葡萄牙", ["PT"] = "葡萄牙",
	["Hungary"] = "匈牙利", ["HU"] = "匈牙利",
	["Bulgaria"] = "保加利亚", ["BG"] = "保加利亚",
	["Kazakhstan"] = "哈萨克斯坦", ["KZ"] = "哈萨克斯坦",
	["Iran"] = "伊朗", ["IR"] = "伊朗",
	["Iraq"] = "伊拉克", ["IQ"] = "伊拉克",
	["Mongolia"] = "蒙古", ["MN"] = "蒙古",
	["Nepal"] = "尼泊尔", ["NP"] = "尼泊尔",
	["Sri Lanka"] = "斯里兰卡", ["LK"] = "斯里兰卡",
	["Myanmar"] = "缅甸", ["MM"] = "缅甸",
	["Cambodia"] = "柬埔寨", ["KH"] = "柬埔寨",
	["Laos"] = "老挝", ["LA"] = "老挝",
	["Brunei"] = "文莱", ["BN"] = "文莱",
	["Qatar"] = "卡塔尔", ["QA"] = "卡塔尔",
	["Kuwait"] = "科威特", ["KW"] = "科威特",
	["Luxembourg"] = "卢森堡", ["LU"] = "卢森堡",
	["Iceland"] = "冰岛", ["IS"] = "冰岛",
	["Estonia"] = "爱沙尼亚", ["EE"] = "爱沙尼亚",
	["Latvia"] = "拉脱维亚", ["LV"] = "拉脱维亚",
	["Lithuania"] = "立陶宛", ["LT"] = "立陶宛",
	["Croatia"] = "克罗地亚", ["HR"] = "克罗地亚",
	["Serbia"] = "塞尔维亚", ["RS"] = "塞尔维亚",
	["Slovakia"] = "斯洛伐克", ["SK"] = "斯洛伐克",
	["Slovenia"] = "斯洛文尼亚", ["SI"] = "斯洛文尼亚",
	["Belarus"] = "白俄罗斯", ["BY"] = "白俄罗斯",
	["Georgia"] = "格鲁吉亚", ["GE"] = "格鲁吉亚",
	["Uzbekistan"] = "乌兹别克斯坦", ["UZ"] = "乌兹别克斯坦",
	["Panama"] = "巴拿马", ["PA"] = "巴拿马",
	["Costa Rica"] = "哥斯达黎加", ["CR"] = "哥斯达黎加",
	["Cuba"] = "古巴", ["CU"] = "古巴",
	["Uruguay"] = "乌拉圭", ["UY"] = "乌拉圭",
	["Venezuela"] = "委内瑞拉", ["VE"] = "委内瑞拉",
	["Ecuador"] = "厄瓜多尔", ["EC"] = "厄瓜多尔",
	["Bolivia"] = "玻利维亚", ["BO"] = "玻利维亚",
	["Paraguay"] = "巴拉圭", ["PY"] = "巴拉圭",
}

local GEO_CITY = {
	["Mountain View"] = "山景城", ["San Francisco"] = "旧金山", ["Los Angeles"] = "洛杉矶",
	["Seattle"] = "西雅图", ["New York"] = "纽约", ["Washington"] = "华盛顿",
	["Chicago"] = "芝加哥", ["Dallas"] = "达拉斯", ["Atlanta"] = "亚特兰大",
	["Miami"] = "迈阿密", ["Ashburn"] = "阿什本", ["Leesburg"] = "利斯堡",
	["San Jose"] = "圣何塞", ["Houston"] = "休斯顿", ["Denver"] = "丹佛",
	["Boston"] = "波士顿", ["Phoenix"] = "凤凰城", ["Portland"] = "波特兰",
	["London"] = "伦敦", ["Paris"] = "巴黎", ["Frankfurt"] = "法兰克福",
	["Amsterdam"] = "阿姆斯特丹", ["Berlin"] = "柏林", ["Munich"] = "慕尼黑",
	["Dublin"] = "都柏林", ["Madrid"] = "马德里", ["Milan"] = "米兰",
	["Tokyo"] = "东京", ["Osaka"] = "大阪", ["Seoul"] = "首尔",
	["Singapore"] = "新加坡", ["Hong Kong"] = "中国香港", ["Taipei"] = "台北",
	["Sydney"] = "悉尼", ["Melbourne"] = "墨尔本", ["Toronto"] = "多伦多",
	["Vancouver"] = "温哥华", ["Brussels"] = "布鲁塞尔", ["Brisbane"] = "布里斯班",
	["Moscow"] = "莫斯科", ["Stockholm"] = "斯德哥尔摩", ["Zurich"] = "苏黎世",
	["Oslo"] = "奥斯陆", ["Helsinki"] = "赫尔辛基", ["Copenhagen"] = "哥本哈根",
	["Bangkok"] = "曼谷", ["Kuala Lumpur"] = "吉隆坡", ["Jakarta"] = "雅加达",
	["Mumbai"] = "孟买", ["Delhi"] = "德里", ["Dubai"] = "迪拜",
	["Istanbul"] = "伊斯坦布尔", ["Tel Aviv"] = "特拉维夫", ["Cairo"] = "开罗",
	["Johannesburg"] = "约翰内斯堡", ["Sao Paulo"] = "圣保罗", ["Buenos Aires"] = "布宜诺斯艾利斯",
	["Mexico City"] = "墨西哥城", ["Santiago"] = "圣地亚哥", ["Lima"] = "利马",
}

function geo_display(ip)
	if not GEO_CACHE then
		GEO_CACHE = {}
		local fs = require "nixio.fs"
		local jsonc = require "luci.jsonc"
		if fs.access(GEO_CACHE_FILE) then
			local c = jsonc.parse(fs.readfile(GEO_CACHE_FILE) or "")
			if type(c) == "table" then GEO_CACHE = c end
		end
	end
	local hit = GEO_CACHE[ip]
	if hit then return hit end

	local raw = geo_lookup(ip)
	if not raw or raw == "" then
		GEO_CACHE[ip] = "未知"
		GEO_CACHE_DIRTY = true
		return "未知"
	end
	local f1, f2, f3, f4, f5 = raw:match("^([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)")
	if not f1 then f1 = raw end
	local out
	if f1 == "中国" then
		if f2 and f2 ~= "0" and f3 and f3 ~= "0" and f2 ~= f3 then
			out = f2 .. " " .. f3
		elseif f2 and f2 ~= "0" then
			out = f2
		else
			out = "中国"
		end
		if f4 and f4 ~= "0" and f4 ~= "" then out = out .. " " .. f4 end
	elseif f1 == "Reserved" then
		out = "保留地址"
	elseif f1 and f1 ~= "0" then
		local cname = GEO_COUNTRY[f1] or GEO_COUNTRY[(f5 or ""):upper()] or f1
		local city = ""
		if f3 and f3 ~= "0" and f3 ~= "" then
			city = GEO_CITY[f3] or f3
		end
		out = cname
		if city ~= "" then out = out .. " " .. city end
		if f4 and f4 ~= "0" and f4 ~= "" and f4 ~= "Reserved" then out = out .. " " .. f4 end
	else
		out = "未知"
	end
	GEO_CACHE[ip] = out
	GEO_CACHE_DIRTY = true
	return out
end
local GEO_CITY_MORE = {
	["Las Vegas"] = "拉斯维加斯", ["Council Bluffs"] = "康瑟尔布拉夫斯", ["The Dalles"] = "达尔斯",
	["Sunnyvale"] = "桑尼维尔", ["Palo Alto"] = "帕洛阿尔托", ["Reston"] = "雷斯顿",
	["Columbus"] = "哥伦布", ["Kansas City"] = "堪萨斯城", ["Salt Lake City"] = "盐湖城",
	["Reno"] = "里诺", ["San Diego"] = "圣迭戈", ["Sacramento"] = "萨克拉门托",
	["Austin"] = "奥斯汀", ["Nashville"] = "纳什维尔", ["Charlotte"] = "夏洛特",
	["Raleigh"] = "罗利", ["Detroit"] = "底特律", ["Minneapolis"] = "明尼阿波利斯",
	["St. Louis"] = "圣路易斯", ["Pittsburgh"] = "匹兹堡", ["Philadelphia"] = "费城",
	["Baltimore"] = "巴尔的摩", ["Tampa"] = "坦帕", ["Orlando"] = "奥兰多",
	["New Orleans"] = "新奥尔良", ["Oklahoma City"] = "俄克拉何马城", ["Omaha"] = "奥马哈",
	["Albuquerque"] = "阿尔伯克基", ["Tucson"] = "图森", ["Honolulu"] = "檀香山",
	["Anchorage"] = "安克雷奇", ["San Antonio"] = "圣安东尼奥", ["Jacksonville"] = "杰克逊维尔",
	["Memphis"] = "孟菲斯", ["Louisville"] = "路易斯维尔", ["Richmond"] = "里士满",
	["Buffalo"] = "布法罗", ["Hartford"] = "哈特福德", ["Providence"] = "普罗维登斯",
	["Manchester"] = "曼彻斯特", ["Edinburgh"] = "爱丁堡", ["Marseille"] = "马赛",
	["Lyon"] = "里昂", ["Hamburg"] = "汉堡", ["Stuttgart"] = "斯图加特",
	["Dusseldorf"] = "杜塞尔多夫", ["Düsseldorf"] = "杜塞尔多夫", ["Vienna"] = "维也纳",
	["Prague"] = "布拉格", ["Warsaw"] = "华沙", ["Budapest"] = "布达佩斯",
	["Bucharest"] = "布加勒斯特", ["Athens"] = "雅典", ["Lisbon"] = "里斯本",
	["Barcelona"] = "巴塞罗那", ["Rome"] = "罗马", ["Naples"] = "那不勒斯",
	["Geneva"] = "日内瓦", ["Tallinn"] = "塔林", ["Riga"] = "里加",
	["Vilnius"] = "维尔纽斯", ["Kyiv"] = "基辅", ["Kiev"] = "基辅",
	["St Petersburg"] = "圣彼得堡", ["Novosibirsk"] = "新西伯利亚", ["Almaty"] = "阿拉木图",
	["Tashkent"] = "塔什干", ["Tehran"] = "德黑兰", ["Baghdad"] = "巴格达",
	["Riyadh"] = "利雅得", ["Jeddah"] = "吉达", ["Doha"] = "多哈",
	["Kuwait City"] = "科威特城", ["Karachi"] = "卡拉奇", ["Lahore"] = "拉合尔",
	["Islamabad"] = "伊斯兰堡", ["Dhaka"] = "达卡", ["Yangon"] = "仰光",
	["Hanoi"] = "河内", ["Ho Chi Minh City"] = "胡志明市", ["Phnom Penh"] = "金边",
	["Vientiane"] = "万象", ["Manila"] = "马尼拉", ["Cebu"] = "宿务",
	["Surabaya"] = "泗水", ["Bandung"] = "万隆", ["Chiang Mai"] = "清迈",
	["Penang"] = "槟城", ["Kaohsiung"] = "高雄", ["Macau"] = "澳门",
	["Busan"] = "釜山", ["Nagoya"] = "名古屋", ["Fukuoka"] = "福冈",
	["Sapporo"] = "札幌", ["Perth"] = "珀斯", ["Auckland"] = "奥克兰",
	["Wellington"] = "惠灵顿", ["Montreal"] = "蒙特利尔", ["Ottawa"] = "渥太华",
	["Calgary"] = "卡尔加里", ["Edmonton"] = "埃德蒙顿", ["Winnipeg"] = "温尼伯",
	["Guadalajara"] = "瓜达拉哈拉", ["Monterrey"] = "蒙特雷", ["Rio de Janeiro"] = "里约热内卢",
	["Brasilia"] = "巴西利亚", ["Bogota"] = "波哥大", ["Quito"] = "基多",
	["Caracas"] = "加拉加斯", ["Havana"] = "哈瓦那", ["Panama City"] = "巴拿马城",
	["Cape Town"] = "开普敦", ["Durban"] = "德班", ["Nairobi"] = "内罗毕",
	["Lagos"] = "拉各斯", ["Accra"] = "阿克拉", ["Casablanca"] = "卡萨布兰卡",
	["Tunis"] = "突尼斯", ["Algiers"] = "阿尔及尔", ["Jerusalem"] = "耶路撒冷",
	["Ankara"] = "安卡拉", ["Amman"] = "安曼", ["Beirut"] = "贝鲁特",
	["Baku"] = "巴库", ["Tbilisi"] = "第比利斯", ["Yerevan"] = "埃里温",
	["Minsk"] = "明斯克",
}

for k, v in pairs(GEO_CITY_MORE) do
	if not GEO_CITY[k] then GEO_CITY[k] = v end
end
local GEO_CUR_DB = nil

function geo_enabled()
	local uci = require("luci.model.uci").cursor()
	local v = uci:get("geoip", "@geoip[0]", "enabled")
	if v == nil then return true end
	return v == "1"
end

function geo_db_path()
	local fs = require "nixio.fs"
	local uci = require("luci.model.uci").cursor()
	local p = uci:get("geoip", "@geoip[0]", "db_path")
	if p and p ~= "" and fs.access(p) then return p end
	local cands = {
		"/mnt/mmcblk0p1/geo/ip2region_v4.xdb",
		"/mnt/sda1/geo/ip2region_v4.xdb",
		"/overlay/usr/share/geo/ip2region_v4.xdb",
		"/usr/share/geo/ip2region_v4.xdb",
		"/tmp/geo/ip2region_v4.xdb",
	}
	for _, c in ipairs(cands) do
		if fs.access(c) then return c end
	end
	if p and p ~= "" then return p end
	return "/mnt/mmcblk0p1/geo/ip2region_v4.xdb"
end

function geo_lookup(ip)
	if not geo_enabled() then return nil end
	local n = geo_ip2n(ip)
	if not n then return nil end
	if ip:match("^10%.") or ip:match("^192%.168%.") or ip:match("^172%.1[6-9]%.")
		or ip:match("^172%.2[0-9]%.") or ip:match("^172%.3[01]%.") or ip:match("^127%.") then
		return "局域网"
	end
	local db = geo_db_path()
	local f = io.open(db, "rb")
	if not f then return nil end
	local il0 = math.floor(n / 16777216) % 256
	local il1 = math.floor(n / 65536) % 256
	local idx = il0 * 256 * 8 + il1 * 8
	local sp = geo_u32(f, 256 + idx)
	local ep = geo_u32(f, 256 + idx + 4)
	if not sp or not ep or ep <= sp then
		f:close()
		return nil
	end
	local lt, rt = 0, math.floor((ep - sp) / 14) - 1
	local data = nil
	while lt <= rt do
		local mid = math.floor((lt + rt) / 2)
		f:seek("set", sp + mid * 14)
		local seg = f:read(14)
		if not seg or #seg < 14 then break end
		local sip = geo_le32(seg, 1)
		local eip = geo_le32(seg, 5)
		local dlen = geo_le16(seg, 9)
		local dptr = geo_le32(seg, 11)
		if n < sip then
			rt = mid - 1
		elseif n > eip then
			lt = mid + 1
		else
			f:seek("set", dptr)
			data = f:read(dlen)
			break
		end
	end
	f:close()
	return data
end

local GEO_NAMES_FILE = "/etc/geoip_names.conf"
local GEO_NAMES_CACHE = nil
local SPEED_NAMES_FILE = "/etc/ipspeed_names.conf"
local SPEED_NAMES_CACHE = nil

local PORT_NAMES = {
	["80"] = "HTTP", ["443"] = "HTTPS", ["53"] = "DNS", ["22"] = "SSH",
	["5228"] = "Google Play", ["5229"] = "Google Play", ["5230"] = "Google Play",
	["3074"] = "Xbox Live", ["3075"] = "Xbox Live", ["88"] = "Kerberos",
	["3478"] = "STUN", ["3479"] = "STUN", ["3480"] = "STUN",
	["27015"] = "Steam", ["27036"] = "Steam", ["27037"] = "Steam",
	["3724"] = "暴雪", ["1119"] = "暴雪", ["6112"] = "暴雪", ["4000"] = "暴雪",
	["500"] = "IPSec", ["4500"] = "IPSec NAT-T", ["1194"] = "OpenVPN",
	["1701"] = "L2TP", ["8200"] = "DLNA", ["8203"] = "DLNA",
	["19302"] = "Google Meet", ["5222"] = "XMPP", ["1900"] = "SSDP",
}

-- /etc/ipspeed_names.conf 格式：
--   [states]
--   TIME_WAIT=等待关闭
--   [ports]
--   443=HTTPS
local function speed_names_load()
	local fs = require "nixio.fs"
	local st = fs.stat(SPEED_NAMES_FILE)
	local mt = (st and st.mtime) or 0
	if SPEED_NAMES_CACHE and SPEED_NAMES_CACHE.mtime == mt then
		return SPEED_NAMES_CACHE.data
	end
	local data = { states = {}, ports = {}, hosts = {} }
	if fs.access(SPEED_NAMES_FILE) then
		local text = fs.readfile(SPEED_NAMES_FILE) or ""
		local sec = "states"
		for line in text:gmatch("[^\r\n]+") do
			local s = line:match("^%s*%[([^%]]+)%]")
			if s then
				sec = s
			elseif not line:match("^%s*#") and line:match("%S") then
				local k, v = line:match("^%s*(.-)%s*=%s*(.-)%s*$")
				if k and v and k ~= "" and v ~= "" and data[sec] then
					data[sec][k] = v
				end
			end
		end
	end
	SPEED_NAMES_CACHE = { mtime = mt, data = data }
	return data
end

function speed_state_name(s)
	if not s or s == "" then return "" end
	local d = speed_names_load()
	return d.states[s] or ""
end

function speed_port_name(p)
	if not p or p == "" then return "" end
	local d = speed_names_load()
	return d.ports[p] or PORT_NAMES[p] or ""
end

function icmp_name(proto, t, c)
	t = tonumber(t) or -1
	local names
	if proto == "icmpv6" then
		names = {
			[1] = "目的不可达", [2] = "包过大", [3] = "超时", [4] = "参数错误",
			[128] = "回显请求", [129] = "回显应答", [133] = "路由请求",
			[134] = "路由通告", [135] = "邻居请求", [136] = "邻居通告", [137] = "重定向",
		}
	else
		names = {
			[0] = "回显应答", [8] = "回显请求", [3] = "目的不可达",
			[11] = "超时", [5] = "重定向", [13] = "时间戳请求", [14] = "时间戳应答",
		}
	end
	return names[t] or ("type " .. t)
end

local function speed_names_section_text(sec)
	local fs = require "nixio.fs"
	local out = {}
	if fs.access(SPEED_NAMES_FILE) then
		local text = fs.readfile(SPEED_NAMES_FILE) or ""
		local cur = "states"
		for line in text:gmatch("[^\r\n]+") do
			local s = line:match("^%s*%[([^%]]+)%]")
			if s then
				cur = s
			elseif cur == sec and line:match("%S") and not line:match("^%s*#") then
				out[#out + 1] = line
			end
		end
	end
	return table.concat(out, "\n")
end

function speed_names_map()
	return speed_names_load()
end

function geo_translate_enabled()
	local uci = require("luci.model.uci").cursor()
	local v = uci:get("geoip", "@geoip[0]", "translate")
	if v == nil then return true end
	return v == "1"
end

function geo_custom_names()
	local fs = require "nixio.fs"
	local st = fs.stat(GEO_NAMES_FILE)
	local mt = (st and st.mtime) or 0
	if GEO_NAMES_CACHE and GEO_NAMES_CACHE.mtime == mt then
		return GEO_NAMES_CACHE.map
	end
	local map = {}
	if fs.access(GEO_NAMES_FILE) then
		local data = fs.readfile(GEO_NAMES_FILE) or ""
		for line in data:gmatch("[^\r\n]+") do
			if not line:match("^%s*#") and line:match("%S") then
				local k, v = line:match("^%s*(.-)%s*=%s*(.-)%s*$")
				if k and v and k ~= "" and v ~= "" then map[k] = v end
			end
		end
	end
	GEO_NAMES_CACHE = { mtime = mt, map = map }
	return map
end

function geo_display(ip)
	if not geo_enabled() then return "" end
	local db = geo_db_path()
	if GEO_CUR_DB ~= db then
		GEO_CACHE = {}
		GEO_CUR_DB = db
		GEO_CACHE_DIRTY = false
	end
	if not GEO_CACHE then
		GEO_CACHE = {}
		local fs = require "nixio.fs"
		local jsonc = require "luci.jsonc"
		if fs.access(GEO_CACHE_FILE) then
			local c = jsonc.parse(fs.readfile(GEO_CACHE_FILE) or "")
			if type(c) == "table" then GEO_CACHE = c end
		end
	end
	local hit = GEO_CACHE[ip]
	if hit then return hit end

	local raw = geo_lookup(ip)
	if not raw or raw == "" then
		GEO_CACHE[ip] = "未知"
		GEO_CACHE_DIRTY = true
		return "未知"
	end
	local f1, f2, f3, f4, f5 = raw:match("^([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)")
	if not f1 then f1 = raw end
	local out
	if f1 == "中国" then
		if f2 and f2 ~= "0" and f3 and f3 ~= "0" and f2 ~= f3 then
			out = f2 .. " " .. f3
		elseif f2 and f2 ~= "0" then
			out = f2
		else
			out = "中国"
		end
		if f4 and f4 ~= "0" and f4 ~= "" then out = out .. " " .. f4 end
	elseif f1 == "Reserved" then
		out = "保留地址"
	elseif f1 and f1 ~= "0" then
		local tr = geo_translate_enabled()
		local custom = tr and geo_custom_names() or {}
		local cname, city = f1, ""
		if tr then
			cname = custom[f1] or GEO_COUNTRY[f1] or GEO_COUNTRY[(f5 or ""):upper()] or f1
			if f3 and f3 ~= "0" and f3 ~= "" then
				city = custom[f3] or GEO_CITY[f3] or f3
			end
		else
			if f3 and f3 ~= "0" and f3 ~= "" then city = f3 end
		end
		out = cname
		if city ~= "" then out = out .. " " .. city end
		if f4 and f4 ~= "0" and f4 ~= "" and f4 ~= "Reserved" then out = out .. " " .. f4 end
	else
		out = "未知"
	end
	GEO_CACHE[ip] = out
	GEO_CACHE_DIRTY = true
	return out
end

function action_geo_update()
	local sys = require "luci.sys"
	local fs = require "nixio.fs"
	local uci = require("luci.model.uci").cursor()
	local out = {}

	local en = luci.http.formvalue("enabled")
	if en ~= nil then
		uci:set("geoip", "@geoip[0]", "enabled", (en == "1") and "1" or "0")
		uci:commit("geoip")
		geo_cache_reset()
	end
	local path = luci.http.formvalue("path")
	if path and path ~= "" then
		uci:set("geoip", "@geoip[0]", "db_path", path)
		uci:commit("geoip")
		geo_cache_reset()
	end

	if luci.http.formvalue("update") == "1" then
		local db = geo_db_path()
		local dir = db:match("^(.*)/[^/]*$") or "/tmp"
		sys.call("mkdir -p '" .. dir .. "'")
		local tmp = db .. ".new"
		local url = "https://raw.githubusercontent.com/lionsoul2014/ip2region/master/data/ip2region_v4.xdb"
		sys.call("curl -sL --max-time 300 -o '" .. tmp .. "' '" .. url .. "'")
		local st = fs.stat(tmp)
		if st and st.size and st.size > 5000000 then
			os.rename(tmp, db)
			geo_cache_reset()
			out.ok = true
		else
			if st then fs.remove(tmp) end
			out.ok = false
			out.error = "下载失败或文件不完整（检查目录是否可写）"
		end
	end

	local db = geo_db_path()
	local st = fs.stat(db)
	out.db = db
	out.enabled = geo_enabled()
	out.size = (st and st.size) or 0
	out.time = os.date("%Y-%m-%d %H:%M")
	luci.http.prepare_content("application/json")
	luci.http.write_json(out)
end
function geo_db_path()
	local uci = require("luci.model.uci").cursor()
	local p = uci:get("geoip", "@geoip[0]", "db_path")
	if p and p ~= "" then return p end
	local fs = require "nixio.fs"
	local cands = {
		"/mnt/mmcblk0p1/geo/ip2region_v4.xdb",
		"/mnt/sda1/geo/ip2region_v4.xdb",
		"/overlay/usr/share/geo/ip2region_v4.xdb",
		"/usr/share/geo/ip2region_v4.xdb",
		"/tmp/geo/ip2region_v4.xdb",
	}
	for _, c in ipairs(cands) do
		if fs.access(c) then return c end
	end
	return "/mnt/mmcblk0p1/geo/ip2region_v4.xdb"
end

function geo_translation_entries()
	local custom = geo_custom_names()
	local out, seen = {}, {}
	for k, v in pairs(GEO_COUNTRY) do
		out[#out + 1] = { k = k, v = custom[k] or v, d = v, t = "country" }
		seen[k] = true
	end
	for k, v in pairs(GEO_CITY) do
		if not seen[k] then
			out[#out + 1] = { k = k, v = custom[k] or v, d = v, t = "city" }
			seen[k] = true
		end
	end
	for k, v in pairs(custom) do
		if not seen[k] then
			out[#out + 1] = { k = k, v = v, d = "", t = "custom" }
		end
	end
	table.sort(out, function(a, b) return a.k < b.k end)
	return out
end

function action_geo_names()
	local fs = require "nixio.fs"
	local uci = require("luci.model.uci").cursor()
	if luci.http.getenv("REQUEST_METHOD") == "POST" then
		local tr = luci.http.formvalue("translate")
		if tr ~= nil then
			uci:set("geoip", "@geoip[0]", "translate", (tr == "1") and "1" or "0")
			uci:commit("geoip")
		end
		local names = luci.http.formvalue("names")
		if names ~= nil then
			if #names > 65536 then names = names:sub(1, 65536) end
			fs.writefile(GEO_NAMES_FILE, names)
		end
		local states = luci.http.formvalue("states")
		local ports = luci.http.formvalue("ports")
		local hosts = luci.http.formvalue("hosts")
		if states ~= nil or ports ~= nil or hosts ~= nil then
			if states and #states > 32768 then states = states:sub(1, 32768) end
			if ports and #ports > 32768 then ports = ports:sub(1, 32768) end
			if hosts and #hosts > 32768 then hosts = hosts:sub(1, 32768) end
			local buf = {}
			buf[#buf + 1] = "# generated by luci ip speed page"
			buf[#buf + 1] = "[states]"
			buf[#buf + 1] = states or ""
			buf[#buf + 1] = ""
			buf[#buf + 1] = "[ports]"
			buf[#buf + 1] = ports or ""
			buf[#buf + 1] = ""
			buf[#buf + 1] = "[hosts]"
			buf[#buf + 1] = hosts or ""
			fs.writefile(SPEED_NAMES_FILE, table.concat(buf, "\n") .. "\n")
		end
		GEO_NAMES_CACHE = nil
		SPEED_NAMES_CACHE = nil
		geo_cache_reset()
		luci.http.prepare_content("application/json")
		luci.http.write_json({ ok = true })
		return
	end
	local tr = uci:get("geoip", "@geoip[0]", "translate")
	if tr == nil then tr = "1" end
	local names = ""
	if fs.access(GEO_NAMES_FILE) then names = fs.readfile(GEO_NAMES_FILE) or "" end
	local res = {
		translate = tr,
		names = names,
		states = speed_names_section_text("states"),
		ports = speed_names_section_text("ports"),
		hosts = speed_names_section_text("hosts"),
	}
	if luci.http.formvalue("only") ~= "1" then
		res.entries = geo_translation_entries()
	end
	luci.http.prepare_content("application/json")
	luci.http.write_json(res)
end
