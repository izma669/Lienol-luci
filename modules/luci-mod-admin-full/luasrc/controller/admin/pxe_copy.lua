module("luci.controller.pxe_copy", package.seeall)

function index()
	entry({"admin", "network", "pxe_copy6"}, call("action_copy6")).leaf = true
end

local function root_dir()
	local uci = require("luci.model.uci").cursor()
	local r = uci:get("dhcp", "@dhcp[0]", "tftp_root")
	if not r or r == "" then r = "/mnt/mmcblk0p1/tftp" end
	return (r:gsub("/+$", ""))
end

local function safe_rel(p)
	if not p or p == "" then return nil end
	if p:find("://", 1, true) then return nil end
	if p:find("..", 1, true) then return nil end
	p = p:gsub("^/+", "")
	if p == "" then return nil end
	return p
end

function action_copy6()
	local addr = luci.http.formvalue("addr") or ""
	local src = safe_rel(luci.http.formvalue("src"))
	local dst = safe_rel(luci.http.formvalue("dst"))
	local out = { ok = false }
	if not src or not dst then
		out.msg = "文件名不合法"
	else
		local root = root_dir()
		local sp = root .. "/" .. src
		local dp = root .. "/" .. dst
		local fi = io.open(sp, "rb")
		if not fi then
			out.msg = "源文件不存在：" .. src
		else
			local data = fi:read("*a")
			fi:close()
			local lan4 = luci.sys.exec("uci -q get network.lan.ipaddr 2>/dev/null") or ""
			lan4 = lan4:gsub("%s+$", "")
			data = data:gsub("(://)%${next%-server}", "%1[${next-server}]")
			if addr and addr ~= "" then
				if lan4 ~= "" then
					local pat = "([%w%+%-%.]+://)" .. lan4:gsub("%.", "%%.")
					data = data:gsub(pat, "%1[" .. addr .. "]")
				end
			end
			local lines = {}
			local pos = 1
			while true do
				local nl = data:find("\n", pos, true)
				local line = nl and data:sub(pos, nl - 1) or data:sub(pos)
				if line:match("^%s*dhcp%s*$") then
					line = line:gsub("dhcp", "dhcp6")
				end
				lines[#lines + 1] = line
				if not nl then break end
				pos = nl + 1
			end
			data = table.concat(lines, "\n")
			local fo = io.open(dp, "wb")
			if not fo then
				out.msg = "无法写入：" .. dst
			else
				fo:write(data)
				fo:close()
				os.execute("chmod 644 '" .. dp .. "' 2>/dev/null")
				out.ok = true
				out.msg = "已生成 " .. dst .. "（已按 IPv6 格式改写）"
			end
		end
	end
	luci.http.prepare_content("application/json")
	luci.http.write_json(out)
end
