local m = Map("snapclient", translate("Snapcast 客户端"),
	translate("从 Snapcast 服务器接收同步音频，输出到本机声卡。"))

local s = m:section(NamedSection, "main", "snapclient")
s.addremove = false
s.anonymous = true

local st = s:option(DummyValue, "_status", translate("运行状态"))
st.rawhtml = true
function st.cfgvalue(self, section)
	local pid = luci.sys.exec("pidof snapclient 2>/dev/null"):gsub("%s+$", "")
	if pid ~= "" then
		return '<span style="color:#1a7f37;font-weight:bold;">运行中 (PID ' .. pid .. ')</span>'
	end
	return '<span style="color:#c00;font-weight:bold;">未运行</span>'
end

local o = s:option(Flag, "enabled", translate("启用"))
o.default = "1"
o.rmempty = false

o = s:option(Value, "server", translate("服务器地址"))
o.placeholder = "192.168.0.254"
o.rmempty = true

o = s:option(Value, "port", translate("端口"))
o.default = "1704"
o.datatype = "port"
o.rmempty = true

o = s:option(ListValue, "logs", translate("日志级别"))
o:value("error", "error")
o:value("warning", "warning")
o:value("notice", "notice")
o:value("info", "info")
o:value("debug", "debug")
o.default = "notice"
o.rmempty = true

o = s:option(Flag, "resample", translate("启用数据流重采样"))
o.default = "0"
o.rmempty = false

o = s:option(ListValue, "resample_format", translate("重采样格式"))
local fs = require "nixio.fs"
luci.sys.call("/usr/bin/soundcard-cap.sh >/dev/null 2>&1")
local cap_txt = fs.readfile("/tmp/soundcard_caps") or ""
local minr, maxr = cap_txt:match("(%d+)%-(%d+) Hz")
local b1, b2 = cap_txt:match("(%d+)%s*/%s*(%d+) bit")
if not b1 then b1 = cap_txt:match("(%d+) bit") end
local rates = {}
for _, r in ipairs({ 22050, 32000, 44100, 48000, 88200, 96000 }) do
	if (not minr or r >= tonumber(minr)) and (not maxr or r <= tonumber(maxr)) then
		rates[#rates + 1] = r
	end
end
if #rates == 0 then rates = { 44100 } end
local bits = {}
for _, b in ipairs({ 16, 24, 32 }) do
	if not b1 or b == tonumber(b1) or b == tonumber(b2) then
		bits[#bits + 1] = b
	end
end
if #bits == 0 then bits = { 16 } end
for _, r in ipairs(rates) do
	for _, b in ipairs(bits) do
		o:value(string.format("%d:%d:*", r, b), string.format("%d Hz / %d bit / 2ch", r, b))
	end
end
o.default = "44100:16:*"
o.rmempty = false

local note = s:option(DummyValue, "_samplenote", "")
note.rawhtml = true
function note.cfgvalue(self, section)
	return '<div style="color:#888;font-size:12px;line-height:1.7;">重采样有音质损耗，如果你的声卡只支持极少数的流格式，为增加兼容性建议统一采样为您声卡设备支持的格式。这里的重采样插件是 Snapclient 自己做的，不用 ALSA 的 plug，采样后的音频流会进入声卡硬件。</div>' ..
		'<style>select[id*="resample_format"]{color:#1a73e8 !important;}select[id*="resample_format"] option{color:#1a73e8 !important;background:#fff;}</style>' ..
		'<script>(function(){var s=document.querySelector(\'select[id*="resample_format"]\');if(s){for(var i=0;i<s.options.length;i++)s.options[i].style.color="#1a73e8";}})();</script>' ..
		'<script>(function(){var cb=document.querySelector(\'input[id*="resample"]\');var sel=document.querySelector(\'select[id*="resample_format"]\');if(!cb||!sel)return;var a=cb.closest(".cbi-value"),b=sel.closest(".cbi-value");if(!a||!b||a===b)return;var fa=a.querySelector(".cbi-value-field"),fb=b.querySelector(".cbi-value-field");if(!fa||!fb)return;fa.style.display="flex";fa.style.alignItems="center";fa.style.gap="10px";fa.appendChild(fb);b.style.display="none";})();</script>' ..
		'<script>(function(){var s=document.querySelector(\'input[id*="main.server"]\'),p=document.querySelector(\'input[id*="main.port"]\');if(!s||!p)return;var a=s.closest(".cbi-value"),b=p.closest(".cbi-value");if(!a||!b||a===b)return;var fa=a.querySelector(".cbi-value-field"),fb=b.querySelector(".cbi-value-field");if(!fa||!fb)return;fa.style.display="flex";fa.style.alignItems="center";fa.style.gap="10px";var l=document.createElement("span");l.textContent="端口";l.style.color="#666";fa.appendChild(l);fa.appendChild(fb);b.style.display="none";})();</script>' ..
		'<script>setTimeout(function(){var l=document.querySelector(\'select[id*="logs"]\');var r=document.querySelector(\'input[id*="resample"]\');if(!l||!r)return;var lr=l.closest(".cbi-value"),rr=r.closest(".cbi-value");if(lr&&rr)lr.parentNode.insertBefore(rr,lr.nextSibling);},300);</script>'
end

local st = s:option(DummyValue, "_streamsel", translate("手动切流"))
st.rawhtml = true
function st.cfgvalue(self, section)
	local streams_url = luci.dispatcher.build_url("admin", "services", "audioctl_streams") or ""
	local switch_url = luci.dispatcher.build_url("admin", "services", "audioctl_switchstream") or ""
	return '<div style="display:flex;align-items:center;gap:8px;">' ..
		'<select id="streamsel" style="min-width:160px;"></select>' ..
		'<button type="button" class="cbi-button cbi-button-apply" onclick="switchStream()">切换</button>' ..
		'<span id="streammsg" style="color:#666;font-size:12px;"></span>' ..
		'</div>' ..
		'<script>' ..
		'function loadStreams(){' ..
		'var x=new XMLHttpRequest();x.open("GET","' .. streams_url .. '?_="+Date.now(),true);' ..
		'x.onreadystatechange=function(){if(x.readyState!==4||x.status!==200)return;' ..
		'var d;try{d=JSON.parse(x.responseText);}catch(e){return;}' ..
		'var s=document.getElementById("streamsel");if(!s)return;s.innerHTML="";' ..
		'for(var i=0;i<(d.streams||[]).length;i++){' ..
		'var o=document.createElement("option");o.value=d.streams[i].id;' ..
		'o.textContent=d.streams[i].id+" ("+(d.streams[i].status||"-")+")";' ..
		'if(d.streams[i].id===d.current)o.selected=true;s.appendChild(o);}' ..
		'};x.send();}' ..
		'function switchStream(){' ..
		'var s=document.getElementById("streamsel");if(!s)return;' ..
		'var m=document.getElementById("streammsg");if(m)m.textContent="切换中…";' ..
		'var x=new XMLHttpRequest();x.open("POST","' .. switch_url .. '",true);' ..
		'x.setRequestHeader("Content-Type","application/x-www-form-urlencoded");' ..
		'x.onreadystatechange=function(){if(x.readyState===4){if(m)m.textContent="已切换";setTimeout(loadStreams,1000);}};' ..
		'x.send("stream="+encodeURIComponent(s.value));}' ..
		'loadStreams();setInterval(loadStreams,15000);' ..
		'</script>'
end

local info = s:option(DummyValue, "_info", translate("实时信息"))
info.rawhtml = true
function info.cfgvalue(self, section)
	local log = luci.sys.exec("logread 2>/dev/null | grep -a snapclient | tail -n 20")

	local function esc(v)
		if not v then return "-" end
		v = tostring(v)
		v = v:gsub("&", "&amp;")
		v = v:gsub("<", "&lt;")
		v = v:gsub(">", "&gt;")
		return v
	end

	local function lastgrep(pat)
		return luci.sys.exec("logread 2>/dev/null | grep -a '" .. pat .. "' | tail -n1") or ""
	end

	local codec, fmt, pcm, rate, ch, diff, stream
	local buf, lat, vol, mute
	local line
	line = lastgrep("Codec:")
	if line ~= "" then codec, fmt = line:match("Codec: ([%w]+), sampleformat: ([-%w:]+)") end
	line = lastgrep("PCM name")
	if line ~= "" then pcm, rate, ch = line:match("PCM name: (.-), sample rate: (%d+) Hz, channels: (%d+)") end
	line = lastgrep("diff to server")
	if line ~= "" then diff = line:match("diff to server %[ms%]: ([-%d%.eE+]+)") end
	line = lastgrep("STREAM")
	if line ~= "" then stream = line:match('"STREAM":"([^"]+)"') end
	local state = "已连接 / 收流中"
	for line in log:gmatch("[^\r\n]+") do
		local v = line:match("buffer: (%d+), latency: (%d+), volume: (%d+), muted: (%d+)")
		if v then buf, lat, vol, mute = v, line:match("latency: (%d+)"), line:match("volume: (%d+)"), line:match("muted: (%d+)") end
		if line:find("No chunk received", 1, true) then
			state = "已连接 / 暂无数据"
		elseif line:find("XRUN", 1, true) or line:find("Not enough frames", 1, true) or line:find("Failed to get chunk", 1, true) then
			state = "已连接 / 数据断续"
		elseif line:find("First chunk", 1, true) or line:find("Sampleformat:", 1, true) or line:find("ServerSettings", 1, true) then
			state = "已连接 / 收流中"
		end
	end

	local ver = luci.sys.exec("LD_LIBRARY_PATH=/usr/lib/snapclient /usr/bin/snapclient --version 2>/dev/null | head -n1"):gsub("%s+$", "")
	local srv_host = luci.sys.exec("uci -q get snapclient.main.server 2>/dev/null"):gsub("%s+$", "")
	if srv_host == "" or not srv_host:match("^[%w%.:%-]+$") then srv_host = "192.168.0.254" end
	local rpc_body = '{"id":1,"jsonrpc":"2.0","method":"Server.GetStatus"}'
	local rpc = luci.sys.exec("wget -q -O - --post-data='" .. rpc_body .. "' http://" .. srv_host .. ":1780/jsonrpc 2>/dev/null") or ""
	local srvver = rpc:match('"snapserver":{[^}]-"version":"([^"]+)"') or rpc:match('"version":"([^"]+)"') or ""
	local last = ""
	local months = { Jan = "01", Feb = "02", Mar = "03", Apr = "04", May = "05", Jun = "06", Jul = "07", Aug = "08", Sep = "09", Oct = "10", Nov = "11", Dec = "12" }
	local lastline = lastgrep("Terminated")
	if lastline == "" then lastline = lastgrep("Connection lost") end
	if lastline ~= "" then
		local ts = lastline:match("^(%a+%s+%a+%s+%d+%s+%d+:%d+:%d+%s+%d+)")
		if ts then
			local mon, day, clock, year = ts:match("^%a+%s+(%a+)%s+(%d+)%s+(%d+:%d+:%d+)%s+(%d+)$")
			if mon and months[mon] then
				last = string.format("%s-%s-%02d %s", year, months[mon], tonumber(day), clock)
			else
				last = ts
			end
		end
	end

	local function fmt_diff(v)
		local n = tonumber(v)
		if not n then return "-" end
		local sign = n < 0 and "-" or ""
		local a = math.abs(n)
		if a >= 3600000 then
			local h = math.floor(a / 3600000)
			local m = math.floor((a % 3600000) / 60000)
			return string.format("%s%d 小时 %d 分", sign, h, m)
		elseif a >= 60000 then
			local m = math.floor(a / 60000)
			local sec = math.floor((a % 60000) / 1000)
			return string.format("%s%d 分 %d 秒", sign, m, sec)
		elseif a >= 1000 then
			return string.format("%s%.2f 秒", sign, a / 1000)
		end
		return string.format("%s%d 毫秒", sign, math.floor(a))
	end

	local running = luci.sys.exec("pidof snapclient 2>/dev/null"):gsub("%s+$", "")
	local state = (running ~= "") and "已连接 / 等待音频流" or "未运行"
	for line in log:gmatch("[^\r\n]+") do
		if line:find("No chunk received", 1, true) then
			state = "已连接 / 暂无数据"
		elseif line:find("XRUN", 1, true) or line:find("Not enough frames", 1, true) or line:find("Failed to get chunk", 1, true) then
			state = "已连接 / 数据断续"
		elseif line:find("First chunk", 1, true) or line:find("Sampleformat:", 1, true) then
			state = "已连接 / 收流中"
		end
	end

	local snd = "-"
	if pcm then
		snd = string.format("%s, %s Hz, %s ch", pcm, rate, ch)
	end

	local bufs = buf and (buf .. " ms") or "-"
	local cliset = "-"
	if lat then
		cliset = string.format("播放延迟调整 %sms / 音量 %s%% / %s",
			lat, vol or "?", mute == "1" and "静音" or "未静音")
	end

	local streamfmt = "-"
	if stream and stream ~= "" then
		streamfmt = stream .. " " .. (codec and string.format("%s %s", codec, fmt or "") or "-")
	end

	local srvdisp = srvver ~= "" and srvver or "未获取"
	local rows = {
		{ "连接状态", state .. " / 服务端 " .. srvdisp, "si_state" },
		{ "接收的流", streamfmt, "si_streamfmt" },
		{ "服务端数据缓存时间", bufs, "si_buffer" },
		{ "客户端参数", cliset, "si_client" },
		{ "实际 ALSA 输出", snd, "si_pcm" },
		{ "最近一次断线/重启", last ~= "" and last or "本次运行未断线" },
	}

	local html = '<table class="table" style="width:100%;">'
	for _, r in ipairs(rows) do
		local val = esc(r[2])
		if r[3] then val = '<span id="' .. r[3] .. '">' .. val .. '</span>' end
		html = html .. string.format(
			'<tr><td style="width:30%%;color:#666;">%s</td><td style="color:#1a7f37;">%s</td></tr>',
			esc(r[1]), val)
	end
	html = html .. '<tr><td style="color:#666;">服务器 PING / 丢包</td><td style="color:#1a7f37;"><span id="srv_rtt">-</span> ms / <span id="srv_loss">-</span>%</td></tr>'
	html = html .. '</table>'

	local tail = luci.sys.exec("logread 2>/dev/null | grep -a snapclient | tail -n 4")
	if tail and tail ~= "" then
		html = html .. '<div id="logrow" style="display:flex;align-items:center;gap:10px;flex-wrap:wrap;margin-top:8px;">' ..
			'<details><summary style="cursor:pointer;color:#666;">展开最近日志</summary>' ..
			'<pre style="margin-top:6px;white-space:pre-wrap;font-size:11px;color:#555;">'
			.. esc(tail) .. '</pre></details>' ..
			'<span style="color:#666;">日志级别</span><span id="logslot"></span></div>'
	end
	html = html .. '<script>(function(){var sel=document.querySelector(\'select[id*="logs"]\');var box=document.getElementById("logslot");var row=sel?sel.closest(".cbi-value"):null;var f=sel?sel.closest(".cbi-value-field"):null;if(sel&&box&&row&&f){box.appendChild(f);row.style.display="none";}})();</script>'

	local ping_url = luci.dispatcher.build_url("admin", "services", "audioctl_ping") or ""
	local info_url = luci.dispatcher.build_url("admin", "services", "audioctl_snapinfo") or ""
	html = html .. '<script>' ..
		'function refreshInfo(){' ..
		'var x=new XMLHttpRequest();' ..
		'x.open("GET","' .. info_url .. '?_="+Date.now(),true);' ..
		'x.onreadystatechange=function(){if(x.readyState!==4||x.status!==200)return;' ..
		'var d;try{d=JSON.parse(x.responseText);}catch(e){return;}' ..
		'function set(id,v){var e=document.getElementById(id);if(e)e.textContent=v||"-";}' ..
		'set("si_state",(d.state||"-")+" / 服务端 ' .. srvdisp .. '");' ..
		'set("si_streamfmt",(d.stream?d.stream+" ":"")+(d.codec?d.codec+" "+(d.fmt||""):"-"));' ..
		'set("si_pcm",d.pcm?(d.pcm+", "+(d.rate||"?")+" Hz, "+(d.ch||"?")+" ch"):"-");' ..
		'set("si_buffer",d.buf?(d.buf+" ms"):"-");' ..
		'set("si_client",d.lat?("播放延迟调整 "+d.lat+"ms / 音量 "+(d.vol||"?")+"% / "+(d.mute==="1"?"静音":"未静音")):"-");' ..
		'};x.send();}' ..
		'refreshInfo();setInterval(refreshInfo,3000);' ..
		'</script>'
	html = html .. '<script>' ..
		'function refreshRtt(){' ..
		'var x=new XMLHttpRequest();' ..
		'x.open("GET","' .. ping_url .. '?host=192.168.0.254&_="+Date.now(),true);' ..
		'x.onreadystatechange=function(){if(x.readyState===4){' ..
		'var p=(x.status===200&&x.responseText)?x.responseText.split("|"):["-","-"];' ..
		'var e=document.getElementById("srv_rtt");if(e)e.textContent=p[0]||"-";' ..
		'var l=document.getElementById("srv_loss");if(l)l.textContent=p[1]||"-";' ..
		'}};x.send();}' ..
		'refreshRtt();setInterval(refreshRtt,5000);' ..
		'</script>'

	return html
end

local vol = s:option(DummyValue, "_vol", translate("音量"))
vol.rawhtml = true
function vol.cfgvalue(self, section)
	local out = luci.sys.exec("wget -q -O - --post-data='{\"id\":1,\"jsonrpc\":\"2.0\",\"method\":\"Server.GetStatus\"}' http://192.168.0.254:1780/jsonrpc 2>/dev/null")
	local cur = out:match('"percent":%s*(%d+)') or "100"
	local html =
		'<div style="display:flex;align-items:center;gap:10px;">' ..
		'<input id="snapvol" type="range" min="0" max="100" step="1" value="' .. cur .. '" style="width:260px;" oninput="snapvolSet(this.value)">' ..
		'<span id="snapvolv" style="min-width:3em;font-weight:bold;">' .. cur .. '%</span>' ..
		'<span style="color:#888;font-size:12px;">Snapcast 软件音量</span>' ..
		'</div>' ..
		'<script>' ..
		'function snapvolSet(v){' ..
		'document.getElementById("snapvolv").textContent=v+"%";' ..
		'var p=location.pathname;var i=p.indexOf("/admin/");var b=i>=0?p.substring(0,i):"";' ..
		'fetch(b+"/admin/services/audioctl_snapvol?v="+encodeURIComponent(v),{credentials:"same-origin"});' ..
		'}' ..
		'</script>'
	return html
end

local hw = s:option(DummyValue, "_hwvol", translate("硬件音量"))
hw.rawhtml = true
function hw.cfgvalue(self, section)
	local out = luci.sys.exec("amixer -c 1 sget 'PCM' 2>/dev/null")
	local cur = out:match("Front Left: Playback %d+ %[(%d+)%%%]") or out:match("Mono: Playback %d+ %[(%d+)%%%]") or "100"
	local html =
		'<div style="display:flex;align-items:center;gap:10px;">' ..
		'<input id="hwvol" type="range" min="0" max="100" step="1" value="' .. cur .. '" style="width:260px;" oninput="hwvolSet(this.value)">' ..
		'<span id="hwvolv" style="min-width:3em;font-weight:bold;">' .. cur .. '%</span>' ..
		'<span style="color:#888;font-size:12px;">USB 声卡 PCM 0-100%</span>' ..
		'</div>' ..
		'<script>' ..
		'function hwvolSet(v){' ..
		'document.getElementById("hwvolv").textContent=v+"%";' ..
		'var p=location.pathname;var i=p.indexOf("/admin/");var b=i>=0?p.substring(0,i):"";' ..
		'fetch(b+"/admin/services/audioctl_volume?v="+encodeURIComponent(v),{credentials:"same-origin"});' ..
		'}' ..
		'</script>'
	return html
end
local rf = s:option(Button, "_refresh", translate("刷新状态"))
rf.inputstyle = "apply"
function rf.write(self, section)
	luci.http.redirect(luci.dispatcher.build_url("admin", "services", "snapclient"))
end

local btn = s:option(Button, "_restart", translate("重启服务"))
btn.inputstyle = "reload"
function btn.write(self, section)
	luci.sys.call("/etc/init.d/snapclient restart >/dev/null 2>&1")
	luci.http.redirect(luci.dispatcher.build_url("admin", "services", "snapclient"))
end

function m.on_after_commit(self)
	luci.sys.call("/etc/init.d/snapclient restart >/dev/null 2>&1")
end

return m
