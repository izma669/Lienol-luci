module("luci.controller.audiomix", package.seeall)

function index()
	entry({"admin", "services", "audiomix"}, cbi("audiomix"), _("音频混合"), 60).dependent = true
	entry({"admin", "services", "audiomix", "apply"}, call("action_apply")).leaf = true
	entry({"admin", "services", "audiomix", "usb"}, call("action_usb")).leaf = true
	entry({"admin", "services", "audiomix", "cardinfo"}, call("action_cardinfo")).leaf = true
	entry({"admin", "services", "audiomix", "volstatus"}, call("action_volstatus")).leaf = true
	entry({"admin", "services", "audiomix", "volume"}, call("action_volume")).leaf = true
	entry({"admin", "services", "audiomix", "schedule"}, call("action_schedule")).leaf = true
	entry({"admin", "services", "audiomix", "playlist"}, call("action_playlist")).leaf = true
end

function action_apply()
	local sys = require "luci.sys"
	local ok = sys.call("/usr/bin/audiomix-apply.sh") == 0
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = ok })
end

function action_usb()
	local sys = require "luci.sys"
	local out = sys.exec("sh /usr/bin/usb-audio-refresh.sh -r 2>&1") or ""
	sys.call("/usr/bin/audiomix-apply.sh >/tmp/audiomix-usb.log 2>&1")
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = true, output = out })
end

function action_cardinfo()
	local sys = require "luci.sys"
	local text = sys.exec("/usr/bin/audiomix-status.sh 2>/dev/null") or ""
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = true, text = text })
end

function action_volstatus()
	local sys = require "luci.sys"
	local v = tonumber((sys.exec("/usr/bin/audiomix-volume.sh get 2>/dev/null") or "0"):match("%d+")) or 0
	luci.http.prepare_content("application/json")
	luci.http.write_json({ volume = v })
end

function action_volume()	local sys = require "luci.sys"
	local v = tonumber(luci.http.formvalue("value")) or 0
	if v < 0 then v = 0 end
	if v > 100 then v = 100 end
	sys.call("/usr/bin/audiomix-volume.sh set " .. tostring(v))
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = true, volume = v })
end

local function uci_get(key, default)
	local v = require("luci.model.uci").cursor():get_first("audiomix", "audiomix", key)
	if v == nil or v == "" then return default end
	return v
end

function action_schedule_status()
	local slots = {}
	for i = 1, 4 do
		slots[#slots + 1] = {
			i = i,
			en = uci_get("vg" .. i .. "_en", "0"),
			start = uci_get("vg" .. i .. "_start", ""),
			["end"] = uci_get("vg" .. i .. "_end", ""),
			volume = uci_get("vg" .. i .. "_volume", "20"),
			days = uci_get("vg" .. i .. "_days", "1,2,3,4,5,6,7"),
		}
	end
	luci.http.prepare_content("application/json")
	luci.http.write_json({
		enabled = uci_get("volguard_enabled", "1"),
		safe_enabled = uci_get("safevol_enabled", "1"),
		safe_volume = uci_get("safevol_volume", "10"),
		slots = slots,
	})
end

function action_schedule()
	local uci = require("luci.model.uci").cursor()
	local sys = require "luci.sys"
	local fields = { "enabled", "safe_enabled", "safe_volume" }
	for i = 1, 4 do
		fields[#fields + 1] = "vg" .. i .. "_en"
		fields[#fields + 1] = "vg" .. i .. "_start"
		fields[#fields + 1] = "vg" .. i .. "_end"
		fields[#fields + 1] = "vg" .. i .. "_volume"
		fields[#fields + 1] = "vg" .. i .. "_days"
	end
	local map = {
		enabled = "volguard_enabled",
		safe_enabled = "safevol_enabled",
		safe_volume = "safevol_volume",
	}
	for i = 1, 4 do
		map["vg" .. i .. "_en"] = "vg" .. i .. "_en"
		map["vg" .. i .. "_start"] = "vg" .. i .. "_start"
		map["vg" .. i .. "_end"] = "vg" .. i .. "_end"
		map["vg" .. i .. "_volume"] = "vg" .. i .. "_volume"
		map["vg" .. i .. "_days"] = "vg" .. i .. "_days"
	end
	for _, f in ipairs(fields) do
		local v = luci.http.formvalue(f)
		if v ~= nil then uci:set("audiomix", "main", map[f], v) end
	end
	uci:commit("audiomix")
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = true })
end

function action_playlist()
	local uci = require("luci.model.uci").cursor()
	local keys = { "en", "time", "days", "mdays", "list", "noautoplay" }
	for i = 1, 4 do
		for _, k in ipairs(keys) do
			local f = "ps" .. i .. "_" .. k
			local v = luci.http.formvalue(f)
			if v ~= nil then uci:set("audiomix", "main", f, v) end
		end
	end
	uci:commit("audiomix")
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = true })
end
