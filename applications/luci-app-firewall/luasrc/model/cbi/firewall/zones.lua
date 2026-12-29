-- Copyright 2008 Steven Barth <steven@midlink.org>
-- Licensed to the public under the Apache License 2.0.

local ds = require "luci.dispatcher"
local fw = require "luci.model.firewall"
local fs = require "nixio.fs"

local m, s, o, p, i, v

m = Map("firewall",
	translate("Firewall - Zone Settings"),
	translate("The firewall creates zones over your network interfaces to control network traffic flow."))

fw.init(m.uci)

s = m:section(TypedSection, "defaults", translate("General Settings"))
s.anonymous = true
s.addremove = false

s:option(Flag, "syn_flood", translate("Enable SYN-flood protection"))

o = s:option(Flag, "drop_invalid", translate("Drop invalid packets"))

p = {
	s:option(ListValue, "input", translate("Input")),
	s:option(ListValue, "output", translate("Output")),
	s:option(ListValue, "forward", translate("Forward"))
}

for i, v in ipairs(p) do
	v:value("REJECT", translate("reject"))
	v:value("DROP", translate("drop"))
	v:value("ACCEPT", translate("accept"))
end

s:option(Flag, "fullcone", translate("Enable FullCone-NAT"))

-- Netfilter flow offload support

local offload = fs.access("/sys/module/xt_FLOWOFFLOAD/refcnt")

if offload then
	o = s:option(DummyValue, "offload_advice",
		translate("Routing/NAT Offloading"),
		translate("Experimental feature. Not fully compatible with QoS/SQM."))
	o.notbr = true

	o = s:option(Flag, "flow_offloading",
		translate("Software flow offloading"),
		translate("Software based offloading for routing/NAT"))
	o.optional = true

	o = s:option(Flag, "flow_offloading_hw",
		translate("Hardware flow offloading"),
		translate("Requires hardware NAT support. Implemented at least for mt7621"))
	o.optional = true
	o:depends( "flow_offloading", 1)
end

local cur_ct_max = (fs.readfile("/proc/sys/net/netfilter/nf_conntrack_max") or "65535"):gsub("%s+", "")
o = s:option(Value, "conntrack_max",
	translate("系统总连接数上限 (nf_conntrack_max)"),
	translate("修改内核全局最大连接跟踪数（默认 65535，范围 1024 ~ 1048576）。保存应用后立即生效并开机自动保持。"))
o:value("16384", "16384")
o:value("32768", "32768")
o:value("65535", "65535 (默认)")
o:value("131072", "131072")
o:value("262144", "262144")
o.default = cur_ct_max
o.placeholder = cur_ct_max
o.cfgvalue = function(self, section)
	local v = fs.readfile("/proc/sys/net/netfilter/nf_conntrack_max")
	if v then
		v = v:gsub("%s+", "")
		if v ~= "" then return v end
	end
	return "65535"
end
o.validate = function(self, value)
	local n = tonumber(value)
	if not n or n ~= math.floor(n) or n < 1024 or n > 1048576 then
		return nil, translate("请输入有效的总连接数上限（整数 1024 ~ 1048576）")
	end
	return tostring(n)
end
o.write = function(self, section, value)
	local n = tonumber(value)
	if not n or n ~= math.floor(n) or n < 1024 or n > 1048576 then return end
	local sval = tostring(n)
	fs.writefile("/proc/sys/net/netfilter/nf_conntrack_max", sval .. "\n")
	if fs.access("/etc/sysctl.d") then
		fs.writefile("/etc/sysctl.d/99-conntrack-max.conf", "net.netfilter.nf_conntrack_max=" .. sval .. "\n")
	end
end
o.remove = function(self, section)
end


s = m:section(TypedSection, "zone", translate("Zones"))
s.template = "cbi/tblsection"
s.anonymous = true
s.addremove = true
s.extedit   = ds.build_url("admin", "network", "firewall", "zones", "%s")

function s.create(self)
	local z = fw:new_zone()
	if z then
		luci.http.redirect(
			ds.build_url("admin", "network", "firewall", "zones", z.sid)
		)
	end
end

function s.remove(self, section)
	return fw:del_zone(section)
end

o = s:option(DummyValue, "_info", translate("Zone ⇒ Forwardings"))
o.template = "cbi/firewall_zoneforwards"
o.cfgvalue = function(self, section)
	return self.map:get(section, "name")
end

p = {
	s:option(ListValue, "input", translate("Input")),
	s:option(ListValue, "output", translate("Output")),
	s:option(ListValue, "forward", translate("Forward"))
}

for i, v in ipairs(p) do
	v:value("REJECT", translate("reject"))
	v:value("DROP", translate("drop"))
	v:value("ACCEPT", translate("accept"))
end

s:option(Flag, "masq", translate("Masquerading"))
s:option(Flag, "mtu_fix", translate("MSS clamping"))

return m
