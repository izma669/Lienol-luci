-- Copyright 2008 Steven Barth <steven@midlink.org>
-- Copyright 2008-2011 Jo-Philipp Wich <jow@openwrt.org>
-- Licensed to the public under the Apache License 2.0.

module("luci.controller.admin.system", package.seeall)

function index()
	local fs = require "nixio.fs"

	entry({"admin", "system"}, alias("admin", "system", "system"), _("System"), 30).index = true
	entry({"admin", "system", "system"}, cbi("admin_system/system"), _("System"), 1)
	entry({"admin", "system", "clock_status"}, post_on({ set = true }, "action_clock_status"))

	entry({"admin", "system", "admin"}, cbi("admin_system/admin"), _("Administration"), 2)

	if fs.access("/bin/opkg") then
		entry({"admin", "system", "packages"}, post_on({ exec = "1" }, "action_packages"), _("Software"), 10)
		entry({"admin", "system", "packages", "ipkg"}, form("admin_system/ipkg"))
	end

	entry({"admin", "system", "startup"}, form("admin_system/startup"), _("Startup"), 45)
	--entry({"admin", "system", "crontab"}, form("admin_system/crontab"), _("Scheduled Tasks"), 46)
	entry({"admin", "system", "crontab"},arcombine(cbi("admin_system/crontab"), cbi("admin_system/crontab-details")),_("Scheduled Tasks"), 46).leaf = true
	if fs.access("/sbin/block") and fs.access("/etc/config/fstab") then
		entry({"admin", "system", "fstab"}, cbi("admin_system/fstab"), _("Mount Points"), 50)
		entry({"admin", "system", "fstab", "mount"}, cbi("admin_system/fstab/mount"), nil).leaf = true
		entry({"admin", "system", "fstab", "swap"},  cbi("admin_system/fstab/swap"),  nil).leaf = true
	end

	local nodes, number = nixio.fs.glob("/sys/class/leds/*")
	if number > 0 then
		entry({"admin", "system", "leds"}, cbi("admin_system/leds"), _("<abbr title=\"Light Emitting Diode\">LED</abbr> Configuration"), 60)
	end

	entry({"admin", "system", "cpufreq"}, template("admin_system/cpufreq"), _("CPU 频率调节"), 65)
	entry({"admin", "system", "cpufreq_status"}, call("action_cpufreq_status"))
	entry({"admin", "system", "cpufreq_save"}, post("action_cpufreq_save"))

	entry({"admin", "system", "flashops"}, call("action_flashops"), _("Backup / Flash Firmware"), 70)
	entry({"admin", "system", "flashops", "reset"}, post("action_reset"))
	entry({"admin", "system", "flashops", "backup"}, post("action_backup"))
	entry({"admin", "system", "flashops", "backupmtdblock"}, post("action_backupmtdblock"))
	entry({"admin", "system", "flashops", "backupfiles"}, form("admin_system/backupfiles"))
	entry({"admin", "system", "flashops", "autoupgrade"}, call("action_autoupgrade"))
	entry({"admin", "system", "flashops", "autoupgrade_status"}, call("action_autoupgrade_status"))
	entry({"admin", "system", "flashops", "autoupgrade_action"}, post("action_autoupgrade_action"))
	entry({"admin", "system", "flashops", "autoupgrade_changelog"}, call("action_autoupgrade_changelog"))
	entry({"admin", "system", "flashops", "autoupgrade_backup"}, post("action_autoupgrade_backup"))

	-- call() instead of post() due to upload handling!
	entry({"admin", "system", "flashops", "restore"}, call("action_restore"))
	entry({"admin", "system", "flashops", "sysupgrade"}, call("action_sysupgrade"))

	entry({"admin", "system", "reboot"}, template("admin_system/reboot"), _("Reboot"), 90)
	entry({"admin", "system", "reboot", "call"}, post("action_reboot"))
end

function action_clock_status()
	local set = tonumber(luci.http.formvalue("set"))
	if set ~= nil and set > 0 then
		local date = os.date("*t", set)
		if date then
			luci.sys.call("date -s '%04d-%02d-%02d %02d:%02d:%02d'" %{
				date.year, date.month, date.day, date.hour, date.min, date.sec
			})
			luci.sys.call("/etc/init.d/sysfixtime restart")
		end
	end

	luci.http.prepare_content("application/json")
	luci.http.write_json({ timestring = os.date("%Y-%m-%d") .. " " .. os.date("%X") .. " " .. luci.i18n.translate(os.date("%A")) })
end

function action_packages()
	local fs = require "nixio.fs"
	local ipkg = require "luci.model.ipkg"
	local submit = (luci.http.formvalue("exec") == "1")
	local update, upgrade
	local changes = false
	local install = { }
	local remove  = { }
	local stdout  = { "" }
	local stderr  = { "" }
	local out, err

	-- Display
	local display = luci.http.formvalue("display") or "installed"

	-- Letter
	local letter = string.byte(luci.http.formvalue("letter") or "A", 1)
	letter = (letter == 35 or (letter >= 65 and letter <= 90)) and letter or 65

	-- Search query
	local query = luci.http.formvalue("query")
	query = (query ~= '') and query or nil


	-- Modifying actions
	if submit then
		-- Packets to be installed
		local ninst = luci.http.formvalue("install")
		local uinst = nil

		-- Install from URL
		local url = luci.http.formvalue("url")
		if url and url ~= '' then
			uinst = url
		end

		-- Do install
		if ninst then
			install[ninst], out, err = ipkg.install(ninst)
			stdout[#stdout+1] = out
			stderr[#stderr+1] = err
			changes = true
		end

		if uinst then
			local pkg
			for pkg in luci.util.imatch(uinst) do
				install[uinst], out, err = ipkg.install(pkg)
				stdout[#stdout+1] = out
				stderr[#stderr+1] = err
				changes = true
			end
		end

		-- Remove packets
		local rem = luci.http.formvalue("remove")
		if rem then
			remove[rem], out, err = ipkg.remove(rem)
			stdout[#stdout+1] = out
			stderr[#stderr+1] = err
			changes = true
		end


		-- Update all packets
		update = luci.http.formvalue("update")
		if update then
			update, out, err = ipkg.update()
			stdout[#stdout+1] = out
			stderr[#stderr+1] = err
		end


		-- Upgrade all packets
		upgrade = luci.http.formvalue("upgrade")
		if upgrade then
			upgrade, out, err = ipkg.upgrade()
			stdout[#stdout+1] = out
			stderr[#stderr+1] = err
		end
	end


	-- List state
	local no_lists = true
	local old_lists = false
	if fs.access("/var/opkg-lists/") then
		local list
		for list in fs.dir("/var/opkg-lists/") do
			no_lists = false
			--[[
			if (fs.stat("/var/opkg-lists/"..list, "mtime") or 0) < (os.time() - (24 * 60 * 60)) then
				old_lists = true
				break
			end
			]]--
		end
	end


	luci.template.render("admin_system/packages", {
		display   = display,
		letter    = letter,
		query     = query,
		install   = install,
		remove    = remove,
		update    = update,
		upgrade   = upgrade,
		no_lists  = no_lists,
		old_lists = old_lists,
		stdout    = table.concat(stdout, ""),
		stderr    = table.concat(stderr, "")
	})

	-- Remove index cache
	if changes then
		fs.unlink("/tmp/luci-indexcache")
	end
end

local function image_supported(image)
	return (os.execute("sysupgrade -T %q >/dev/null" % image) == 0)
end

local function image_checksum(image)
	return (luci.sys.exec("md5sum %q" % image):match("^([^%s]+)"))
end

local function image_sha256_checksum(image)
	return (luci.sys.exec("sha256sum %q" % image):match("^([^%s]+)"))
end

local function supports_sysupgrade()
	return nixio.fs.access("/lib/upgrade/platform.sh")
end

local function supports_reset()
	return (os.execute([[grep -sq "^overlayfs:/overlay / overlay " /proc/mounts]]) == 0)
end

local function storage_size()
	local size = 0
	if nixio.fs.access("/proc/mtd") then
		for l in io.lines("/proc/mtd") do
			local d, s, e, n = l:match('^([^%s]+)%s+([^%s]+)%s+([^%s]+)%s+"([^%s]+)"')
			if n == "linux" or n == "firmware" then
				size = tonumber(s, 16)
				break
			end
		end
	elseif nixio.fs.access("/proc/partitions") then
		for l in io.lines("/proc/partitions") do
			local x, y, b, n = l:match('^%s*(%d+)%s+(%d+)%s+([^%s]+)%s+([^%s]+)')
			if b and n and not n:match('[0-9]') then
				size = tonumber(b) * 1024
				break
			end
		end
	end
	return size
end


function action_flashops()
	--
	-- Overview
	--
	luci.template.render("admin_system/flashops", {
		reset_avail   = supports_reset(),
		upgrade_avail = supports_sysupgrade()
	})
end

function action_sysupgrade()
	local fs = require "nixio.fs"
	local http = require "luci.http"
	local image_tmp = "/tmp/firmware.img"

	local fp
	http.setfilehandler(
		function(meta, chunk, eof)
			if not fp and meta and meta.name == "image" then
				fp = io.open(image_tmp, "w")
			end
			if fp and chunk then
				fp:write(chunk)
			end
			if fp and eof then
				fp:close()
			end
		end
	)

	if not luci.dispatcher.test_post_security() then
		fs.unlink(image_tmp)
		return
	end

	--
	-- Cancel firmware flash
	--
	if http.formvalue("cancel") then
		fs.unlink(image_tmp)
		http.redirect(luci.dispatcher.build_url('admin/system/flashops'))
		return
	end

	--
	-- Initiate firmware flash
	--
	local step = tonumber(http.formvalue("step") or 1)
	if step == 1 then
		if image_supported(image_tmp) then
			luci.template.render("admin_system/upgrade", {
				checksum = image_checksum(image_tmp),
				sha256ch = image_sha256_checksum(image_tmp),
				storage  = storage_size(),
				size     = (fs.stat(image_tmp, "size") or 0)
			})
		else
			fs.unlink(image_tmp)
			luci.template.render("admin_system/flashops", {
				reset_avail   = supports_reset(),
				upgrade_avail = supports_sysupgrade(),
				image_invalid = true
			})
		end
	--
	-- Start sysupgrade flash
	--
	elseif step == 2 then
		local keep = (http.formvalue("keep")) and "" or "-n"
		luci.template.render("admin_system/applyreboot", {
			title = luci.i18n.translate("Flashing..."),
			msg   = luci.i18n.translate("The system is flashing now.<br /> DO NOT POWER OFF THE DEVICE!<br /> Wait a few minutes before you try to reconnect. It might be necessary to renew the address of your computer to reach the device again, depending on your settings."),
			addr  = (#keep > 0) and "192.168.1.1" or nil
		})
		fork_exec("sleep 1; killall dropbear uhttpd; sleep 1; /sbin/sysupgrade %s %q" %{ keep, image_tmp })
	end
end

function action_backup()
	local reader = ltn12_popen("sysupgrade --create-backup - 2>/dev/null")

	luci.http.header(
		'Content-Disposition', 'attachment; filename="backup-%s-%s.tar.gz"' %{
			luci.sys.hostname(),
			os.date("%Y-%m-%d")
		})

	luci.http.prepare_content("application/x-targz")
	luci.ltn12.pump.all(reader, luci.http.write)
end

function action_backupmtdblock()
	local http = require "luci.http"
	local mv = http.formvalue("mtdblockname")
	local m, s, n = mv:match('^([^%s]+)/([^%s]+)/([^%s]+)')

	local reader = ltn12_popen("cat /dev/mtd%s" % n)

	luci.http.header(
		'Content-Disposition', 'attachment; filename="backup-%s-%s-%s.bin"' %{
			luci.sys.hostname(), m,
			os.date("%Y-%m-%d")
		})

	luci.http.prepare_content("application/octet-stream")
	luci.ltn12.pump.all(reader, luci.http.write)
end

function action_restore()
	local fs = require "nixio.fs"
	local http = require "luci.http"
	local archive_tmp = "/tmp/restore.tar.gz"

	local fp
	http.setfilehandler(
		function(meta, chunk, eof)
			if not fp and meta and meta.name == "archive" then
				fp = io.open(archive_tmp, "w")
			end
			if fp and chunk then
				fp:write(chunk)
			end
			if fp and eof then
				fp:close()
			end
		end
	)

	if not luci.dispatcher.test_post_security() then
		fs.unlink(archive_tmp)
		return
	end

	local upload = http.formvalue("archive")
	if upload and #upload > 0 then
		luci.template.render("admin_system/applyreboot")
		os.execute("tar -C / -xzf %q >/dev/null 2>&1" % archive_tmp)
		luci.sys.reboot()
		return
	end

	http.redirect(luci.dispatcher.build_url('admin/system/flashops'))
end

function action_reset()
	if supports_reset() then
		luci.template.render("admin_system/applyreboot", {
			title = luci.i18n.translate("Erasing..."),
			msg   = luci.i18n.translate("The system is erasing the configuration partition now and will reboot itself when finished."),
			addr  = "192.168.1.1"
		})

		fork_exec("sleep 1; killall dropbear uhttpd; sleep 1; jffs2reset -y && reboot")
		return
	end

	http.redirect(luci.dispatcher.build_url('admin/system/flashops'))
end

function action_passwd()
	local p1 = luci.http.formvalue("pwd1")
	local p2 = luci.http.formvalue("pwd2")
	local stat = nil

	if p1 or p2 then
		if p1 == p2 then
			stat = luci.sys.user.setpasswd("root", p1)
		else
			stat = 10
		end
	end

	luci.template.render("admin_system/passwd", {stat=stat})
end

function action_reboot()
	local force = luci.http.formvalue("force")
	if force then
		os.execute("reboot -f >/dev/null 2>&1")
	else
		luci.sys.reboot()
	end
end

function fork_exec(command)
	local pid = nixio.fork()
	if pid > 0 then
		return
	elseif pid == 0 then
		-- change to root dir
		nixio.chdir("/")

		-- patch stdin, out, err to /dev/null
		local null = nixio.open("/dev/null", "w+")
		if null then
			nixio.dup(null, nixio.stderr)
			nixio.dup(null, nixio.stdout)
			nixio.dup(null, nixio.stdin)
			if null:fileno() > 2 then
				null:close()
			end
		end

		-- replace with target command
		nixio.exec("/bin/sh", "-c", command)
	end
end

function ltn12_popen(command)

	local fdi, fdo = nixio.pipe()
	local pid = nixio.fork()

	if pid > 0 then
		fdo:close()
		local close
		return function()
			local buffer = fdi:read(2048)
			local wpid, stat = nixio.waitpid(pid, "nohang")
			if not close and wpid and stat == "exited" then
				close = true
			end

			if buffer and #buffer > 0 then
				return buffer
			elseif close then
				fdi:close()
				return nil
			end
		end
	elseif pid == 0 then
		nixio.dup(fdo, nixio.stdout)
		fdi:close()
		fdo:close()
		nixio.exec("/bin/sh", "-c", command)
	end
end


function action_autoupgrade()
	local tmpl = require "luci.template"
	tmpl.render("admin_system/autoupgrade")
end

local function au_readfile(p)
	local f = io.open(p, "r")
	if not f then return nil end
	local d = f:read("*a")
	f:close()
	return d
end

local function au_trim(s)
	return (s or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

local function au_parse_kv(raw)
	local t = {}
	if not raw then return t end
	for line in raw:gmatch("[^\r\n]+") do
		local k, v = line:match("^([%w_]+)=(.*)$")
		if k then t[k] = v end
	end
	return t
end

function action_autoupgrade_status()
	local uci = require "luci.model.uci".cursor()
	local jsonc = require "luci.jsonc"
	local sys = require "luci.sys"
	local fs = require "nixio.fs"
	local http = require "luci.http"

	local cfg = {
		mode = uci:get("autoupgrade", "main", "mode") or "disabled",
		base_url = uci:get("autoupgrade", "main", "base_url") or "",
		branch = uci:get("autoupgrade", "main", "branch") or "auto",
		check_interval = uci:get("autoupgrade", "main", "check_interval") or "daily",
		check_weekday = uci:get("autoupgrade", "main", "check_weekday") or "0",
		check_monthday = uci:get("autoupgrade", "main", "check_monthday") or "1",
		check_hour = uci:get("autoupgrade", "main", "check_hour") or "3",
		check_minute = uci:get("autoupgrade", "main", "check_minute") or "0",
		flash_mode = uci:get("autoupgrade", "main", "flash_mode") or "scheduled",
		flash_hour = uci:get("autoupgrade", "main", "flash_hour") or "4",
		flash_minute = uci:get("autoupgrade", "main", "flash_minute") or "30",
		keep_config = uci:get("autoupgrade", "main", "keep_config") or "1"
	}

	local board_raw = au_trim(au_readfile("/tmp/sysinfo/board_name"))
	local board = board_raw:gsub(",", "_"):gsub("[^A-Za-z0-9._-]", "")
	local model = au_trim(au_readfile("/tmp/sysinfo/model"))
	local branch = cfg.branch
	if branch == "" or branch == "auto" then
		local rel = au_readfile("/etc/openwrt_release") or ""
		branch = rel:match("DISTRIB_RELEASE=['\"]?(%d+%.%d+)") or "19.07"
	end
	local kernel_ver = au_trim(sys.exec("uname -r") or "")
	local st_kv = au_parse_kv(au_readfile("/tmp/fw_autoupgrade.status"))
	local rd_kv = au_parse_kv(au_readfile("/tmp/autoupgrade.ready"))
	local remote = nil
	local rraw = au_readfile("/tmp/fw_latest.json")
	if rraw and #rraw > 2 then
		remote = jsonc.parse(rraw)
	end
	local versions = {}
	local vraw = au_readfile("/tmp/fw_versions.json")
	if vraw and #vraw > 2 then
		local vp = jsonc.parse(vraw)
		if type(vp) == "table" then versions = vp end
	end

	local last_md5 = uci:get("autoupgrade", "state", "last_md5") or ""
	local last_sha = uci:get("autoupgrade", "state", "last_sha256") or ""
	local local_build_time = au_trim(au_readfile("/rom/etc/fw_build_time") or "")
	if local_build_time == "" then
		local_build_time = au_trim(au_readfile("/etc/fw_build_time") or "")
	end
	if local_build_time == "" then
		local_build_time = au_trim(uci:get("autoupgrade", "state", "last_build_time") or "")
	end
	if local_build_time == "" and (last_sha ~= "" or last_md5 ~= "") then
		if remote and ((last_sha ~= "" and remote.sha256 == last_sha) or (last_md5 ~= "" and remote.md5 == last_md5)) then
			local_build_time = au_trim(remote.build_time or "")
		end
		if local_build_time == "" then
			for _, v in ipairs(versions) do
				if (last_sha ~= "" and v.sha256 == last_sha) or (last_md5 ~= "" and v.md5 == last_md5) then
					local_build_time = au_trim(v.build_time or "")
					if local_build_time ~= "" then break end
				end
			end
		end
	end
	if local_build_time == "" then
		local st_rom = fs.stat("/rom/usr/lib/opkg/status") or fs.stat("/rom/etc/openwrt_release")
		if st_rom and st_rom.mtime and st_rom.mtime > 946684800 then
			local_build_time = os.date("%Y-%m-%d %H:%M:%S", st_rom.mtime)
		else
			local_build_time = au_trim(sys.exec("uname -v") or "")
		end
	end
	local local_build_id = au_trim(au_readfile("/rom/etc/fw_build_id") or "")
	if local_build_id == "" then
		local_build_id = au_trim(au_readfile("/etc/fw_build_id") or "")
	end
	if local_build_id == "" then
		local_build_id = au_trim(uci:get("autoupgrade", "state", "last_build_id") or "")
	end
	if local_build_id == "" and (last_sha ~= "" or last_md5 ~= "") then
		if remote and ((last_sha ~= "" and remote.sha256 == last_sha) or (last_md5 ~= "" and remote.md5 == last_md5)) then
			local_build_id = au_trim(remote.build_id or "")
		end
		if local_build_id == "" then
			for _, v in ipairs(versions) do
				if (last_sha ~= "" and v.sha256 == last_sha) or (last_md5 ~= "" and v.md5 == last_md5) then
					local_build_id = au_trim(v.build_id or "")
					if local_build_id ~= "" then break end
				end
			end
		end
	end
	local kernel_build = local_build_time .. (kernel_ver ~= "" and (" (内核 " .. kernel_ver .. ")") or "")

	local df_line = sys.exec("df -k /tmp 2>/dev/null | awk 'NR==2{print $2,$4}'") or ""
	local tmp_tot, tmp_av = df_line:match("(%d+)%s+(%d+)")

	local ready = nil
	if rd_kv.VERSION and fs.access("/tmp/autoupgrade.bin") then
		ready = {
			version = rd_kv.VERSION,
			build_time = rd_kv.BUILD_TIME or rd_kv.VERSION,
			dir = rd_kv.DIR or "",
			md5 = rd_kv.MD5 or "",
			sha256 = rd_kv.SHA256 or "",
			size = tonumber(rd_kv.SIZE) or 0,
			verified_at = rd_kv.VERIFIED_AT or ""
		}
	end

	local cron_lines = {}
	local craw = au_readfile("/etc/crontabs/root") or ""
	for line in craw:gmatch("[^\r\n]+") do
		if line:find("# fw-autoupgrade", 1, true) then
			local expr = line:match("^([^/]+)")
			local act = line:match("fw%-autoupgrade%s+([%w_]+)")
			if expr and act then
				cron_lines[#cron_lines + 1] = au_trim(expr) .. " (" .. (act == "cron_check" and "检查下载" or "自动刷写") .. ")"
			end
		end
	end

	local log_txt = sys.exec("tail -n 60 /tmp/fw-autoupgrade.log 2>/dev/null") or ""
	local cl_txt = au_readfile("/tmp/fw_changelog.txt") or ""
	local resolved_raw = au_readfile("/tmp/fw_resolved_url") or ""
	local resolved_url = au_trim(resolved_raw:match("^([^\r\n]+)") or "")

	local resp = {
		hostname = sys.hostname() or "openwrt",
		model = model,
		board = board,
		branch = branch,
		kernel_ver = kernel_ver,
		local_build_time = local_build_time,
		local_build_id = local_build_id,
		kernel_build = kernel_build,
		tmp_total_kb = tonumber(tmp_tot) or 0,
		tmp_avail_kb = tonumber(tmp_av) or 0,
		cfg = cfg,
		last_version = uci:get("autoupgrade", "state", "last_version") or "",
		last_md5 = uci:get("autoupgrade", "state", "last_md5") or "",
		last_check = uci:get("autoupgrade", "state", "last_check") or "",
		run_state = st_kv.STATE or "",
		run_msg = st_kv.MSG or "",
		dl_cur = tonumber(st_kv.DL_CUR) or 0,
		dl_tot = tonumber(st_kv.DL_TOT) or 0,
		remote = remote,
		versions = versions,
		ready = ready,
		cron_active = (#cron_lines > 0),
		cron_summary = table.concat(cron_lines, "  |  "),
		resolved_url = resolved_url,
		changelog = cl_txt,
		log = log_txt
	}

	http.prepare_content("application/json")
	http.write_json(resp)
end

function action_autoupgrade_action()
	local http = require "luci.http"
	local uci = require "luci.model.uci".cursor()
	local sys = require "luci.sys"
	local fs = require "nixio.fs"
	local act = au_trim(http.formvalue("act") or "")

	http.prepare_content("application/json")

	if act == "save" then
		local mode = http.formvalue("mode") or "disabled"
		if mode ~= "disabled" and mode ~= "download_only" and mode ~= "auto" then mode = "disabled" end
		local base_url = au_trim(http.formvalue("base_url") or "")
		if base_url == "" then mode = "disabled" end
		local branch = au_trim(http.formvalue("branch") or "auto")
		if branch == "" then branch = "auto" end
		local iv = http.formvalue("check_interval") or "daily"
		if iv ~= "daily" and iv ~= "weekly" and iv ~= "monthly" and iv ~= "every12h" and iv ~= "every6h" then iv = "daily" end
		local wday = tonumber(http.formvalue("check_weekday")) or 0
		if wday < 0 or wday > 6 then wday = 0 end
		local mday = tonumber(http.formvalue("check_monthday")) or 1
		if mday < 1 or mday > 31 then mday = 1 end
		local ch = tonumber(http.formvalue("check_hour")) or 3
		if ch < 0 or ch > 23 then ch = 3 end
		local cm = tonumber(http.formvalue("check_minute")) or 0
		if cm < 0 or cm > 59 then cm = 0 end
		local fmode = http.formvalue("flash_mode") or "scheduled"
		if fmode ~= "scheduled" and fmode ~= "immediate" then fmode = "scheduled" end
		local fh = tonumber(http.formvalue("flash_hour")) or 4
		if fh < 0 or fh > 23 then fh = 4 end
		local fm = tonumber(http.formvalue("flash_minute")) or 30
		if fm < 0 or fm > 59 then fm = 30 end
		local keep = (http.formvalue("keep_config") == "0") and "0" or "1"

		if not fs.access("/etc/config/autoupgrade") then
			local f = io.open("/etc/config/autoupgrade", "w")
			if f then f:close() end
		end
		uci:set("autoupgrade", "main", "autoupgrade")
		uci:set("autoupgrade", "main", "mode", mode)
		uci:set("autoupgrade", "main", "base_url", base_url)
		uci:set("autoupgrade", "main", "branch", branch)
		uci:set("autoupgrade", "main", "check_interval", iv)
		uci:set("autoupgrade", "main", "check_weekday", tostring(wday))
		uci:set("autoupgrade", "main", "check_monthday", tostring(mday))
		uci:set("autoupgrade", "main", "check_hour", tostring(ch))
		uci:set("autoupgrade", "main", "check_minute", tostring(cm))
		uci:set("autoupgrade", "main", "flash_mode", fmode)
		uci:set("autoupgrade", "main", "flash_hour", tostring(fh))
		uci:set("autoupgrade", "main", "flash_minute", tostring(fm))
		uci:set("autoupgrade", "main", "keep_config", keep)
		if not uci:get("autoupgrade", "state") then
			uci:set("autoupgrade", "state", "state")
		end
		uci:commit("autoupgrade")
		sys.call("rm -f /tmp/fw_resolved_url >/dev/null 2>&1")
		if base_url == "" then
			sys.call("rm -f /tmp/fw_latest.json /tmp/fw_versions.json /tmp/fw_resolved_url /tmp/fw_changelog.txt /tmp/fw_autoupgrade.status >/dev/null 2>&1")
		end
		sys.call("/usr/sbin/fw-autoupgrade sync_cron >/dev/null 2>&1")
		http.write_json({ ok = true, msg = (base_url == "" and "已清空升级地址，自动升级已切回被动关闭状态" or "配置已保存并同步定时任务") })
		return
	end

	if act == "check" then
		sys.call("/usr/sbin/fw-autoupgrade check >/dev/null 2>&1 &")
		http.write_json({ ok = true, msg = "正在联网检查最新版本..." })
	elseif act == "download" then
		local tdir = au_trim(http.formvalue("dir") or "")
		if tdir ~= "" and not tdir:match("^[A-Za-z0-9._-]+$") then
			http.write_json({ ok = false, error = "非法版本目录" })
			return
		end
		local arg = (tdir ~= "") and (" " .. tdir) or ""
		sys.call("/usr/sbin/fw-autoupgrade download" .. arg .. " >/dev/null 2>&1 &")
		http.write_json({ ok = true, msg = "已开始下载所选固件至 /tmp 并校验..." })
	elseif act == "flash" then
		local kc = http.formvalue("keep_config")
		local karg = ""
		if kc == "0" then
			karg = " 0"
		elseif kc == "1" then
			karg = " 1"
		end
		sys.call("/usr/sbin/fw-autoupgrade flash" .. karg .. " >/dev/null 2>&1 &")
		http.write_json({ ok = true, msg = "已触发安全刷写升级，请勿断电！" })
	elseif act == "clean" then
		sys.call("/usr/sbin/fw-autoupgrade clean >/dev/null 2>&1")
		http.write_json({ ok = true, msg = "已清理 /tmp 固件缓存" })
	elseif act == "mark_current" then
		local tdir = au_trim(http.formvalue("dir") or "")
		if tdir ~= "" and not tdir:match("^[A-Za-z0-9._-]+$") then tdir = "" end
		local arg = (tdir ~= "") and (" " .. tdir) or ""
		sys.call("/usr/sbin/fw-autoupgrade mark_current" .. arg .. " >/dev/null 2>&1")
		http.write_json({ ok = true, msg = "已将所选云端版本标记为本机当前已装版本" })
	else
		http.write_json({ ok = false, error = "未知操作" })
	end
end


function action_autoupgrade_changelog()
	local http = require "luci.http"
	local sys = require "luci.sys"
	local dir = au_trim(http.formvalue("dir") or "")
	http.prepare_content("application/json")

	local resolved_raw = au_readfile("/tmp/fw_resolved_url") or ""
	local lines = {}
	for l in resolved_raw:gmatch("[^\r\n]+") do lines[#lines + 1] = au_trim(l) end
	local resolved_dir = lines[2] or ""
	if resolved_dir == "" then
		http.write_json({ ok = false, changelog = "" })
		return
	end

	local url = ""
	if dir ~= "" and dir:match("^[A-Za-z0-9._-]+$") then
		url = resolved_dir .. "/" .. dir .. "/changelog.txt"
	else
		local cl = au_readfile("/tmp/fw_changelog.txt") or ""
		http.write_json({ ok = true, changelog = cl })
		return
	end

	local cmd
	if sys.call("command -v curl >/dev/null 2>&1") == 0 then
		cmd = "curl -fsSL --connect-timeout 6 --max-time 10 " .. luci.util.shellquote(url) .. " 2>/dev/null"
	else
		cmd = "wget -q -T 10 -O - " .. luci.util.shellquote(url) .. " 2>/dev/null"
	end
	local txt = sys.exec(cmd) or ""
	http.write_json({ ok = true, dir = dir, changelog = txt })
end

function action_autoupgrade_backup()
	local sys = require "luci.sys"
	local http = require "luci.http"
	local ltn12 = require "luci.ltn12"
	local host = (sys.hostname() or "openwrt"):gsub("[^A-Za-z0-9._-]", "_")
	if host == "" then host = "openwrt" end
	local fname = string.format("%s-%s.tar.gz", host, os.date("%Y%m%d-%H%M%S"))
	local reader = ltn12_popen("sysupgrade --create-backup - 2>/dev/null")
	http.header('Content-Disposition', 'attachment; filename="' .. fname .. '"')
	http.header('X-Backup-Filename', fname)
	http.prepare_content("application/x-targz")
	ltn12.pump.all(reader, http.write)
end

local function cf_read_trim(path)
	local fs = require "nixio.fs"
	local s = fs.readfile(path)
	if not s then return "" end
	return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function cf_split_words(s)
	local t = {}
	for w in (s or ""):gmatch("%S+") do
		t[#t + 1] = w
	end
	return t
end

function action_cpufreq_status()
	local fs = require "nixio.fs"
	local http = require "luci.http"
	local uci = require "luci.model.uci".cursor()

	http.prepare_content("application/json")

	local temp_c = nil
	local raw_t = cf_read_trim("/sys/class/thermal/thermal_zone0/temp")
	local tn = tonumber(raw_t)
	if tn and tn > 0 then
		if tn > 1000 then
			temp_c = string.format("%.1f", tn / 1000)
		else
			temp_c = string.format("%.1f", tn)
		end
	end

	local base0 = "/sys/devices/system/cpu/cpu0/cpufreq"
	if not fs.access(base0 .. "/scaling_governor") then
		local ncpu = 0
		local fixed_mhz = ""
		local cf = io.open("/proc/cpuinfo", "r")
		if cf then
			for line in cf:lines() do
				if line:match("^processor%s*:") then ncpu = ncpu + 1 end
				if fixed_mhz == "" then
					local m = line:match("^[Cc][Pp][Uu]%s+[Mm][Hh][Zz]%s*:%s*([%d%.]+)")
						or line:match("^BogoMIPS%s*:%s*([%d%.]+)")
					if m then fixed_mhz = tostring(math.floor((tonumber(m) or 0) + 0.5)) end
				end
			end
			cf:close()
		end
		if ncpu < 1 then ncpu = 1 end
		local model = cf_read_trim("/tmp/sysinfo/model")
		http.write_json({
			supported = false,
			ncpu      = ncpu,
			model     = model,
			fixed_mhz = fixed_mhz,
			temp_c    = temp_c
		})
		return
	end

	local avail_govs = cf_split_words(cf_read_trim(base0 .. "/scaling_available_governors"))
	local avail_freqs = cf_split_words(cf_read_trim(base0 .. "/scaling_available_frequencies"))
	table.sort(avail_freqs, function(a, b) return (tonumber(a) or 0) < (tonumber(b) or 0) end)

	local hw_min = cf_read_trim(base0 .. "/cpuinfo_min_freq")
	local hw_max = cf_read_trim(base0 .. "/cpuinfo_max_freq")

	local cores = {}
	for i = 0, 63 do
		local d = "/sys/devices/system/cpu/cpu" .. i .. "/cpufreq"
		if fs.access(d .. "/scaling_governor") then
			cores[#cores + 1] = {
				id  = i,
				gov = cf_read_trim(d .. "/scaling_governor"),
				cur = cf_read_trim(d .. "/scaling_cur_freq"),
				min = cf_read_trim(d .. "/scaling_min_freq"),
				max = cf_read_trim(d .. "/scaling_max_freq")
			}
		end
	end

	local cfg = {
		enabled  = uci:get("cpufreq", "main", "enabled") or "0",
		governor = uci:get("cpufreq", "main", "governor") or "",
		min_freq = uci:get("cpufreq", "main", "min_freq") or "",
		max_freq = uci:get("cpufreq", "main", "max_freq") or ""
	}

	http.write_json({
		supported   = true,
		hw_min      = hw_min,
		hw_max      = hw_max,
		avail_govs  = avail_govs,
		avail_freqs = avail_freqs,
		cores       = cores,
		temp_c      = temp_c,
		config      = cfg
	})
end

function action_cpufreq_save()
	local fs = require "nixio.fs"
	local http = require "luci.http"
	local sys = require "luci.sys"
	local uci = require "luci.model.uci".cursor()

	http.prepare_content("application/json")

	local base0 = "/sys/devices/system/cpu/cpu0/cpufreq"
	if not fs.access(base0 .. "/scaling_governor") then
		http.write_json({ ok = false, error = "当前设备不支持 CPU 调频" })
		return
	end

	local enabled = (http.formvalue("enabled") == "1") and "1" or "0"
	local gov = (http.formvalue("governor") or ""):gsub("%s+", "")
	local minf = (http.formvalue("min_freq") or ""):gsub("%s+", "")
	local maxf = (http.formvalue("max_freq") or ""):gsub("%s+", "")

	if gov ~= "" then
		local valid = false
		for _, g in ipairs(cf_split_words(cf_read_trim(base0 .. "/scaling_available_governors"))) do
			if g == gov then valid = true; break end
		end
		if not valid then
			http.write_json({ ok = false, error = "不支持的调度器：" .. gov })
			return
		end
	end

	if minf ~= "" and not minf:match("^%d+$") then
		http.write_json({ ok = false, error = "最低频率参数无效" })
		return
	end
	if maxf ~= "" and not maxf:match("^%d+$") then
		http.write_json({ ok = false, error = "最高频率参数无效" })
		return
	end
	if minf ~= "" and maxf ~= "" and tonumber(minf) > tonumber(maxf) then
		minf, maxf = maxf, minf
	end

	if not fs.access("/etc/config/cpufreq") then
		local f = io.open("/etc/config/cpufreq", "w")
		if f then f:close() end
	end

	uci:set("cpufreq", "main", "cpufreq")
	uci:set("cpufreq", "main", "enabled", enabled)
	uci:set("cpufreq", "main", "governor", gov)
	uci:set("cpufreq", "main", "min_freq", minf)
	uci:set("cpufreq", "main", "max_freq", maxf)
	uci:commit("cpufreq")

	sys.call("/etc/init.d/cpufreq enable >/dev/null 2>&1")
	sys.call("/etc/init.d/cpufreq restart >/dev/null 2>&1")

	local msg
	if enabled == "1" then
		msg = string.format("已保存并立即生效（%s，开机自动应用）", gov ~= "" and gov or "默认调度器")
	else
		msg = "已关闭自定义调频，并已恢复系统默认动态调频"
	end
	http.write_json({ ok = true, msg = msg })
end
