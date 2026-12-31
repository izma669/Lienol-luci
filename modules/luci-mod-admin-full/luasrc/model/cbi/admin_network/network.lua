-- Copyright 2008 Steven Barth <steven@midlink.org>
-- Copyright 2008 Jo-Philipp Wich <jow@openwrt.org>
-- Licensed to the public under the Apache License 2.0.

local fs = require "nixio.fs"
local utl = require "luci.util"

m = Map("network", translate("Interfaces"))
m.pageaction = false
m:section(SimpleSection).template = "admin_network/iface_overview"

if fs.access("/etc/init.d/dsl_control") then
	dsl = m:section(TypedSection, "dsl", translate("DSL"))

	dsl.anonymous = true

	annex = dsl:option(ListValue, "annex", translate("Annex"))
	annex:value("a", translate("Annex A + L + M (all)"))
	annex:value("b", translate("Annex B (all)"))
	annex:value("j", translate("Annex J (all)"))
	annex:value("m", translate("Annex M (all)"))
	annex:value("bdmt", translate("Annex B G.992.1"))
	annex:value("b2", translate("Annex B G.992.3"))
	annex:value("b2p", translate("Annex B G.992.5"))
	annex:value("at1", translate("ANSI T1.413"))
	annex:value("admt", translate("Annex A G.992.1"))
	annex:value("alite", translate("Annex A G.992.2"))
	annex:value("a2", translate("Annex A G.992.3"))
	annex:value("a2p", translate("Annex A G.992.5"))
	annex:value("l", translate("Annex L G.992.3 POTS 1"))
	annex:value("m2", translate("Annex M G.992.3"))
	annex:value("m2p", translate("Annex M G.992.5"))

	tone = dsl:option(ListValue, "tone", translate("Tone"))
	tone:value("", translate("auto"))
	tone:value("a", translate("A43C + J43 + A43"))
	tone:value("av", translate("A43C + J43 + A43 + V43"))
	tone:value("b", translate("B43 + B43C"))
	tone:value("bv", translate("B43 + B43C + V43"))

	xfer_mode = dsl:option(ListValue, "xfer_mode", translate("Encapsulation mode"))
	xfer_mode:value("", translate("auto"))
	xfer_mode:value("atm", translate("ATM (Asynchronous Transfer Mode)"))
	xfer_mode:value("ptm", translate("PTM/EFM (Packet Transfer Mode)"))

	line_mode = dsl:option(ListValue, "line_mode", translate("DSL line mode"))
	line_mode:value("", translate("auto"))
	line_mode:value("adsl", translate("ADSL"))
	line_mode:value("vdsl", translate("VDSL"))

	firmware = dsl:option(Value, "firmware", translate("Firmware File"))

	m.pageaction = true
end

-- Show ATM bridge section if we have the capabilities
if fs.access("/usr/sbin/br2684ctl") then
	atm = m:section(TypedSection, "atm-bridge", translate("ATM Bridges"),
		translate("ATM bridges expose encapsulated ethernet in AAL5 " ..
			"connections as virtual Linux network interfaces which can " ..
			"be used in conjunction with DHCP or PPP to dial into the " ..
			"provider network."))

	atm.addremove = true
	atm.anonymous = true

	atm.create = function(self, section)
		local sid = TypedSection.create(self, section)
		local max_unit = -1

		m.uci:foreach("network", "atm-bridge",
			function(s)
				local u = tonumber(s.unit)
				if u ~= nil and u > max_unit then
					max_unit = u
				end
			end)

		m.uci:set("network", sid, "unit", max_unit + 1)
		m.uci:set("network", sid, "atmdev", 0)
		m.uci:set("network", sid, "encaps", "llc")
		m.uci:set("network", sid, "payload", "bridged")
		m.uci:set("network", sid, "vci", 35)
		m.uci:set("network", sid, "vpi", 8)

		return sid
	end

	atm:tab("general", translate("General Setup"))
	atm:tab("advanced", translate("Advanced Settings"))

	vci    = atm:taboption("general", Value, "vci", translate("ATM Virtual Channel Identifier (VCI)"))
	vpi    = atm:taboption("general", Value, "vpi", translate("ATM Virtual Path Identifier (VPI)"))
	encaps = atm:taboption("general", ListValue, "encaps", translate("Encapsulation mode"))
	encaps:value("llc", translate("LLC"))
	encaps:value("vc", translate("VC-Mux"))

	atmdev  = atm:taboption("advanced", Value, "atmdev", translate("ATM device number"))
	unit    = atm:taboption("advanced", Value, "unit", translate("Bridge unit number"))
	payload = atm:taboption("advanced", ListValue, "payload", translate("Forwarding mode"))
	payload:value("bridged", translate("bridged"))
	payload:value("routed", translate("routed"))
	m.pageaction = true
end

local packet_steering = fs.access("/usr/libexec/network/packet-steering.sh") or fs.access("/usr/libexec/network/packet-steering.uc")
local network = require "luci.model.network"
do
	local s = m:section(NamedSection, "globals", "globals", translate("Global network options"))

	if network:has_ipv6() then
		local o = s:option(Value, "ula_prefix", translate("IPv6 ULA-Prefix"),
			translate('ULA for IPv6 is analogous to IPv4 private network addressing.') ..
			translate('This prefix is randomly generated at first install.'))
		o.datatype = "ip6addr"
		o.rmempty = true
		m.pageaction = true
	end

	if packet_steering then
		local o = s:option(ListValue, "packet_steering", translate("Packet Steering"), translate("Enable packet steering across CPUs. May help or hinder network speed."))
		o:value('', translate('Disabled'))
		o:value('1', translate('Enabled'))
		o:value('2', translate('Enabled (all CPUs)'))

		local o = s:option(ListValue, "steering_flows", translate('Steering flows (<abbr title="Receive Packet Steering">RPS</abbr>)'),
			translate('Directs packet flows to specific CPUs where the local socket owner listens (the local service).') .. 
			translate('Note: this setting is for local services on the device only (not for forwarding).'))
		o:value('', translate('Standard: none'))
		o:value('128', translate('Suggested: 128'))
		o:value('256', translate('256'))
		o:depends("packet_steering", "1")
		o:depends("packet_steering", "2")
		o.datatype = "uinteger"
	end
	local function read_sysctl_num(path)
		local f = io.open(path, "r")
		if not f then return nil end
		local v = tonumber((f:read("*l") or ""):match("%d+"))
		f:close()
		return v
	end
	local function fmt_bytes_cur(v)
		if not v then return "未知" end
		if v >= 1048576 then
			return string.format("%d 字节 (%.2f MB)", v, v / 1048576)
		elseif v >= 1024 then
			return string.format("%d 字节 (%.0f KB)", v, v / 1024)
		end
		return string.format("%d 字节", v)
	end
	local function make_rmem_desc()
		return '单个 Socket 最大接收缓冲。系统默认 163840 (160KB)；推荐：128MB内存填 524288 (512KB)，256~512MB内存/5G大流量或BBR填 1048576 (1MB) ~ 2097152 (2MB)，留空恢复默认。'
	end
	local function make_wmem_desc()
		return '单个 Socket 最大发送缓冲。建议与接收缓冲一致：5G大流量/BBR推荐 1048576 (1MB)，高并发/千兆内网传文件可填 2097152 (2MB)，留空恢复默认 163840。'
	end
	local function make_backlog_desc()
		local r_txt = fmt_bytes_cur(read_sysctl_num("/proc/sys/net/core/rmem_max"))
		local w_txt = fmt_bytes_cur(read_sysctl_num("/proc/sys/net/core/wmem_max"))
		local b_val = read_sysctl_num("/proc/sys/net/core/netdev_max_backlog")
		local b_txt = b_val and tostring(b_val) or "未知"
		return '突发大流量时内核待处理数据包队列长度。系统默认 1000；推荐：多设备并发/5G大流量填 2000 ~ 4000，留空恢复默认 1000。' ..
			'<script type="text/javascript">(function(){' ..
			'var m={net_rmem_max:"' .. r_txt .. '",net_wmem_max:"' .. w_txt .. '",net_backlog:"' .. b_txt .. '"};' ..
			'for(var k in m){' ..
			'var el=document.querySelector("input[id$=\\"_" + k + "\\"],input[id$=\\"." + k + "\\"]");' ..
			'if(!el)continue;' ..
			'var sp=document.getElementById("nb_cur_"+k);' ..
			'if(!sp){sp=document.createElement("span");sp.id="nb_cur_"+k;sp.style.cssText="margin-left:10px;color:#0b5ed7;font-weight:600;white-space:nowrap;";el.parentNode.insertBefore(sp,el.nextSibling);}' ..
			'sp.textContent="当前内核生效值：" + m[k];' ..
			'}})();</script>'
	end

	local o_rmem = s:option(Value, "net_rmem_max", "内核接收缓冲区上限 (rmem_max，字节)", make_rmem_desc())
	o_rmem.datatype = "range(163840, 16777216)"
	o_rmem.placeholder = "默认 163840 (推荐 1048576)"
	o_rmem.rmempty = true

	local o_wmem = s:option(Value, "net_wmem_max", "内核发送缓冲区上限 (wmem_max，字节)", make_wmem_desc())
	o_wmem.datatype = "range(163840, 16777216)"
	o_wmem.placeholder = "默认 163840 (推荐 1048576)"
	o_wmem.rmempty = true

	local o_backlog = s:option(Value, "net_backlog", "网卡收包队列长度 (netdev_max_backlog)", make_backlog_desc())
	o_backlog.datatype = "range(500, 16384)"
	o_backlog.placeholder = "默认 1000 (推荐 2000)"
	o_backlog.rmempty = true

	m._refresh_netbuf_desc = function()
		if o_backlog then o_backlog.description = make_backlog_desc() end
	end

	local o_eth = s:option(ListValue, "irq_cpu_eth", "有线网卡 IRQ 绑定 CPU (edma)",
		"手动指定有线网口硬中断运行核心。推荐：多核轮询（将各收发队列的硬中断自动分散到多个 CPU 核心），或手动绑定至单个核心。")
	o_eth:value("", "系统默认 (CPU0)")
	o_eth:value("1", "CPU0")
	o_eth:value("2", "CPU1")
	o_eth:value("4", "CPU2")
	o_eth:value("8", "CPU3")
	o_eth:value("roundrobin", "多核轮询 (推荐)")
	o_eth.rmempty = true

	local o_5g = s:option(ListValue, "irq_cpu_wifi5g", "无线 5G IRQ 绑定 CPU (ath10k)",
		"手动指定 5G Wi-Fi 硬中断运行核心。推荐：CPU2（大流量峰值独占一个核心，把 CPU0 留给系统与 OwnTone 等后台插件）。")
	o_5g:value("", "系统默认 (CPU0)")
	o_5g:value("1", "CPU0")
	o_5g:value("2", "CPU1")
	o_5g:value("4", "CPU2 (推荐)")
	o_5g:value("8", "CPU3")
	o_5g.rmempty = true

	local o_2g = s:option(ListValue, "irq_cpu_wifi2g", "无线 2.4G IRQ 绑定 CPU (ath10k)",
		"手动指定 2.4G Wi-Fi 硬中断运行核心。推荐：CPU3（与有线网卡、5G CPU2 分开，避免抢核）。")
	o_2g:value("", "系统默认 (CPU0)")
	o_2g:value("1", "CPU0")
	o_2g:value("2", "CPU1")
	o_2g:value("4", "CPU2")
	o_2g:value("8", "CPU3 (推荐)")
	o_2g.rmempty = true

	m.pageaction = true
end


m.on_after_commit = function(self)
	os.execute("/usr/libexec/network/apply-netbuf.sh >/dev/null 2>&1")
	os.execute("/usr/libexec/network/apply-irq.sh >/dev/null 2>&1")
	if self._refresh_netbuf_desc then self._refresh_netbuf_desc() end
end

return m