module("luci.controller.irq_affinity", package.seeall)

function index()
	entry({"admin", "network", "irq_status"}, call("action_irq_status")).leaf = true
end

local function read_affinity(irq)
	local f = io.open("/proc/irq/" .. irq .. "/smp_affinity", "r")
	if not f then return "?" end
	local v = (f:read("*l") or ""):gsub("%s+", ""):lower()
	f:close()
	return v
end

local function mask_label(m)
	if m == "1" or m == "01" then return "CPU0"
	elseif m == "2" or m == "02" then return "CPU1"
	elseif m == "4" or m == "04" then return "CPU2"
	elseif m == "8" or m == "08" then return "CPU3"
	elseif m == "f" or m == "0f" then return "默认(CPU0)"
	elseif m == "mixed" then return "多核轮询"
	else return "0x" .. (m or "?")
	end
end

function action_irq_status()
	local http = require "luci.http"
	local res = {
		eth = { label = "有线网卡 (edma) 硬中断", irqs = {}, affinity = "", cpus = {0, 0, 0, 0} },
		wifi2g = { label = "无线 2.4G (ath10k) 硬中断", irqs = {}, affinity = "", cpus = {0, 0, 0, 0} },
		wifi5g = { label = "无线 5G (ath10k) 硬中断", irqs = {}, affinity = "", cpus = {0, 0, 0, 0} },
		net_rx = { label = "NET_RX 软中断", irqs = "softirq", affinity = "RPS多核", cpus = {0, 0, 0, 0} },
		net_tx = { label = "NET_TX 软中断", irqs = "softirq", affinity = "软中断", cpus = {0, 0, 0, 0} },
		cpu_stat = {}
	}

	local eth_affs = {}
	local ath_seen = 0
	local f = io.open("/proc/interrupts", "r")
	if f then
		for line in f:lines() do
			local irq, c0, c1, c2, c3, rest = line:match("^%s*(%d+):%s*(%d+)%s+(%d+)%s+(%d+)%s+(%d+)%s+(.*)$")
			if irq then
				c0, c1, c2, c3 = tonumber(c0) or 0, tonumber(c1) or 0, tonumber(c2) or 0, tonumber(c3) or 0
				if rest:find("ath10k_ahb", 1, true) then
					ath_seen = ath_seen + 1
					local target = nil
					if rest:find(" 200 ", 1, true) then
						target = res.wifi2g
					elseif rest:find(" 201 ", 1, true) then
						target = res.wifi5g
					elseif ath_seen == 1 then
						target = res.wifi2g
					elseif ath_seen == 2 then
						target = res.wifi5g
					end
					if target then
						target.irqs[#target.irqs + 1] = irq
						target.cpus[1] = target.cpus[1] + c0
						target.cpus[2] = target.cpus[2] + c1
						target.cpus[3] = target.cpus[3] + c2
						target.cpus[4] = target.cpus[4] + c3
						target.affinity = mask_label(read_affinity(irq))
					end
				elseif rest:find("edma_eth_", 1, true) then
					res.eth.irqs[#res.eth.irqs + 1] = irq
					res.eth.cpus[1] = res.eth.cpus[1] + c0
					res.eth.cpus[2] = res.eth.cpus[2] + c1
					res.eth.cpus[3] = res.eth.cpus[3] + c2
					res.eth.cpus[4] = res.eth.cpus[4] + c3
					eth_affs[read_affinity(irq)] = true
				end
			end
		end
		f:close()
	end

	local aff_cnt, last_aff = 0, ""
	for k, _ in pairs(eth_affs) do aff_cnt = aff_cnt + 1; last_aff = k end
	res.eth.affinity = aff_cnt > 1 and mask_label("mixed") or mask_label(last_aff)
	res.eth.irqs = #res.eth.irqs > 0 and (res.eth.irqs[1] .. "~" .. res.eth.irqs[#res.eth.irqs] .. " (" .. #res.eth.irqs .. "队列)") or "-"
	res.wifi2g.irqs = #res.wifi2g.irqs > 0 and table.concat(res.wifi2g.irqs, ",") or "-"
	res.wifi5g.irqs = #res.wifi5g.irqs > 0 and table.concat(res.wifi5g.irqs, ",") or "-"

	local sf = io.open("/proc/softirqs", "r")
	if sf then
		for line in sf:lines() do
			local name, c0, c1, c2, c3 = line:match("^%s*([A-Z_]+):%s*(%d+)%s+(%d+)%s+(%d+)%s+(%d+)")
			if name == "NET_RX" then
				res.net_rx.cpus = { tonumber(c0) or 0, tonumber(c1) or 0, tonumber(c2) or 0, tonumber(c3) or 0 }
			elseif name == "NET_TX" then
				res.net_tx.cpus = { tonumber(c0) or 0, tonumber(c1) or 0, tonumber(c2) or 0, tonumber(c3) or 0 }
			end
		end
		sf:close()
	end

	local st = io.open("/proc/stat", "r")
	if st then
		for line in st:lines() do
			local idx, rest = line:match("^cpu(%d+)%s+(.+)$")
			if idx then
				local vals = {}
				for num in rest:gmatch("%d+") do vals[#vals + 1] = tonumber(num) or 0 end
				local total = 0
				for i = 1, #vals do total = total + vals[i] end
				local idle = (vals[4] or 0) + (vals[5] or 0)
				res.cpu_stat[tonumber(idx) + 1] = { total, idle }
			end
		end
		st:close()
	end

	http.prepare_content("application/json")
	http.write_json(res)
end
