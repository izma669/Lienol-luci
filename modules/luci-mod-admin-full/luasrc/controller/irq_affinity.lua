module("luci.controller.irq_affinity", package.seeall)

function index()
	entry({"admin", "network", "irq_status"}, call("action_irq_status")).leaf = true
end

local function read_trim(path)
	local f = io.open(path, "r")
	if not f then return "" end
	local v = (f:read("*l") or ""):gsub("^%s+", ""):gsub("%s+$", "")
	f:close()
	return v
end

local function read_affinity(irq)
	local v = read_trim("/proc/irq/" .. irq .. "/smp_affinity"):lower()
	return v ~= "" and v or "?"
end

local function detect_ncpu()
	local n = 0
	local f = io.open("/proc/interrupts", "r")
	if f then
		local hdr = f:read("*l") or ""
		for _ in hdr:gmatch("CPU%d+") do n = n + 1 end
		f:close()
	end
	if n > 0 then return n end
	local sf = io.open("/proc/stat", "r")
	if sf then
		for line in sf:lines() do
			if line:match("^cpu%d+%s") then n = n + 1 end
		end
		sf:close()
	end
	return n > 0 and n or 1
end

local function mask_label(m, ncpu)
	if not m or m == "" then return "-" end
	if m == "mixed" then return "多核轮询" end
	local num = tonumber(m, 16)
	if not num or num <= 0 then return "0x" .. m end
	local all_mask = 0
	for i = 0, (ncpu or 1) - 1 do
		all_mask = all_mask + (2 ^ i)
	end
	if ncpu > 1 and num == all_mask then
		return "默认(全核)"
	end
	for i = 0, 30 do
		if num == (2 ^ i) then
			return "CPU" .. i
		end
	end
	return "0x" .. m
end

local function make_zeros(n)
	local t = {}
	for i = 1, n do t[i] = 0 end
	return t
end

local function detect_eth_meta()
	local fs = require "nixio.fs"
	local ifaces = {}
	local drv = nil
	for path in fs.glob("/sys/class/net/eth*") do
		local name = path:match("([^/]+)$")
		if name and not name:find(".", 1, true) then
			ifaces[name] = true
			if not drv then
				local link = fs.readlink(path .. "/device/driver")
				if link then
					drv = link:match("([^/]+)$")
				end
			end
		end
	end
	return ifaces, drv
end

local function get_wifi_irq_map()
	local fs = require "nixio.fs"
	local sys = require "luci.sys"
	local cache_path = "/tmp/irq_wifi_map.cache"
	local map2g, map5g, drv = {}, {}, nil

	local content = fs.readfile(cache_path)
	if not content or content == "" then
		local lines = {}
		for pdir in fs.glob("/sys/class/ieee80211/phy*") do
			local pn = pdir:match("([^/]+)$")
			local irq = read_trim(pdir .. "/device/irq")
			local link = fs.readlink(pdir .. "/device/driver")
			local d = link and link:match("([^/]+)$") or ""
			if irq ~= "" and irq ~= "0" then
				local info = sys.exec("iw phy " .. pn .. " info 2>/dev/null") or ""
				local has5 = info:find("5180 MHz", 1, true) or info:find("5200 MHz", 1, true) or info:find("5745 MHz", 1, true) or info:find("Band 2:", 1, true)
				local has2 = info:find("2412 MHz", 1, true) or info:find("2437 MHz", 1, true) or info:find("Band 1:", 1, true)
				local band = "2g"
				if has5 and not has2 then
					band = "5g"
				elseif has2 and not has5 then
					band = "2g"
				elseif pn == "phy1" then
					band = "5g"
				end
				lines[#lines + 1] = band .. ":" .. irq .. ":" .. d
			end
		end
		content = table.concat(lines, "\n")
		if content ~= "" then
			fs.writefile(cache_path, content)
		end
	end

	for line in (content or ""):gmatch("[^\r\n]+") do
		local band, irq, d = line:match("^([^:]+):(%d+):(.*)$")
		if band == "2g" and irq then map2g[irq] = true end
		if band == "5g" and irq then map5g[irq] = true end
		if d and d ~= "" and not drv then drv = d end
	end
	return map2g, map5g, drv
end

local function is_eth_irq(rest, eth_ifaces)
	if rest:find("edma_eth_", 1, true) then return true, "edma" end
	if rest:find("mvneta", 1, true) then return true, "mvneta" end
	if rest:find("mtk_soc_eth", 1, true) or rest:find("fe_int", 1, true) or rest:find("1e100000.ethernet", 1, true) then
		return true, "mtk_eth"
	end
	for _, pat in ipairs({ "igb", "igc", "e1000", "r8169", "r8125", "stmmac", "gmac", "nss" }) do
		if rest:find(pat, 1, true) then return true, pat end
	end
	for name, _ in pairs(eth_ifaces) do
		-- Match exact token e.g. "eth0", "eth1", "eth0-rx", "eth0-tx"
		if rest:match("%f[%w]" .. name .. "%f[^%w]") then
			return true, nil
		end
	end
	return false, nil
end

function action_irq_status()
	local http = require "luci.http"
	local ncpu = detect_ncpu()
	local eth_ifaces, eth_drv = detect_eth_meta()
	local wifi2g_map, wifi5g_map, wifi_drv = get_wifi_irq_map()

	local res = {
		ncpu = ncpu,
		eth = { label = "有线网卡硬中断", irqs = {}, affinity = "", cpus = make_zeros(ncpu) },
		wifi2g = { label = "无线 2.4G 硬中断", irqs = {}, affinity = "", cpus = make_zeros(ncpu) },
		wifi5g = { label = "无线 5G 硬中断", irqs = {}, affinity = "", cpus = make_zeros(ncpu) },
		net_rx = { label = "NET_RX 软中断", irqs = "softirq", affinity = "RPS多核", cpus = make_zeros(ncpu) },
		net_tx = { label = "NET_TX 软中断", irqs = "softirq", affinity = "软中断", cpus = make_zeros(ncpu) },
		cpu_stat = {}
	}

	local eth_affs = {}
	local detected_eth_drv = eth_drv
	local detected_wifi_drv = wifi_drv
	local ath_seen = 0

	local f = io.open("/proc/interrupts", "r")
	if f then
		local first = true
		for line in f:lines() do
			if first then
				first = false
			else
				local irq, tail = line:match("^%s*(%d+):%s*(.+)$")
				if irq and tail then
					local counts = {}
					local pos = 1
					for i = 1, ncpu do
						local s, e, num = tail:find("(%d+)", pos)
						if not s then break end
						counts[i] = tonumber(num) or 0
						pos = e + 1
					end
					if #counts == ncpu then
						local rest = tail:sub(pos)
						local matched_wifi = false
						if wifi2g_map[irq] then
							matched_wifi = true
							res.wifi2g.irqs[#res.wifi2g.irqs + 1] = irq
							for i = 1, ncpu do res.wifi2g.cpus[i] = res.wifi2g.cpus[i] + counts[i] end
							res.wifi2g.affinity = mask_label(read_affinity(irq), ncpu)
						elseif wifi5g_map[irq] then
							matched_wifi = true
							res.wifi5g.irqs[#res.wifi5g.irqs + 1] = irq
							for i = 1, ncpu do res.wifi5g.cpus[i] = res.wifi5g.cpus[i] + counts[i] end
							res.wifi5g.affinity = mask_label(read_affinity(irq), ncpu)
						elseif rest:find("ath10k_ahb", 1, true) then
							matched_wifi = true
							detected_wifi_drv = detected_wifi_drv or "ath10k"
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
								for i = 1, ncpu do target.cpus[i] = target.cpus[i] + counts[i] end
								target.affinity = mask_label(read_affinity(irq), ncpu)
							end
						end

						if not matched_wifi then
							local ok_eth, dname = is_eth_irq(rest, eth_ifaces)
							if ok_eth then
								if not detected_eth_drv and dname then detected_eth_drv = dname end
								res.eth.irqs[#res.eth.irqs + 1] = irq
								for i = 1, ncpu do res.eth.cpus[i] = res.eth.cpus[i] + counts[i] end
								eth_affs[read_affinity(irq)] = true
							end
						end
					end
				end
			end
		end
		f:close()
	end

	if detected_eth_drv and detected_eth_drv ~= "" then
		res.eth.label = "有线网卡 (" .. detected_eth_drv .. ") 硬中断"
	end
	if detected_wifi_drv and detected_wifi_drv ~= "" then
		res.wifi2g.label = "无线 2.4G (" .. detected_wifi_drv .. ") 硬中断"
		res.wifi5g.label = "无线 5G (" .. detected_wifi_drv .. ") 硬中断"
	end

	local aff_cnt, last_aff = 0, ""
	for k, _ in pairs(eth_affs) do aff_cnt = aff_cnt + 1; last_aff = k end
	res.eth.affinity = aff_cnt > 1 and mask_label("mixed", ncpu) or mask_label(last_aff, ncpu)
	if #res.eth.irqs > 3 then
		res.eth.irqs = res.eth.irqs[1] .. "~" .. res.eth.irqs[#res.eth.irqs] .. " (" .. #res.eth.irqs .. "队列)"
	elseif #res.eth.irqs > 0 then
		res.eth.irqs = table.concat(res.eth.irqs, ",")
	else
		res.eth.irqs = "-"
	end
	res.wifi2g.irqs = #res.wifi2g.irqs > 0 and table.concat(res.wifi2g.irqs, ",") or "-"
	res.wifi5g.irqs = #res.wifi5g.irqs > 0 and table.concat(res.wifi5g.irqs, ",") or "-"
	if res.wifi2g.affinity == "" then res.wifi2g.affinity = "-" end
	if res.wifi5g.affinity == "" then res.wifi5g.affinity = "-" end

	local sf = io.open("/proc/softirqs", "r")
	if sf then
		for line in sf:lines() do
			local name, tail = line:match("^%s*([A-Z_]+):%s*(.+)$")
			if name == "NET_RX" or name == "NET_TX" then
				local counts = make_zeros(ncpu)
				local i = 1
				for num in tail:gmatch("%d+") do
					if i <= ncpu then
						counts[i] = tonumber(num) or 0
						i = i + 1
					end
				end
				if name == "NET_RX" then
					res.net_rx.cpus = counts
				else
					res.net_tx.cpus = counts
				end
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
