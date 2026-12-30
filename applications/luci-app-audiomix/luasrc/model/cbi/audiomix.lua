local m, s, o

m = Map("audiomix", translate("音频混合"),
	translate("三路音源统一进入 USB 声卡。采样率在这里统一设置，ALSA dmix 负责混合。"))

s = m:section(NamedSection, "main", "audiomix")
s.anonymous = true
s.addremove = false

s:tab("output", translate("输出设置"))
s:tab("volguard", translate("定时音量"))
s:tab("card", translate("声卡检测"))

o = s:taboption("output", ListValue, "rate", translate("dmix 直通采样率"))
o:value("44100", "44100 Hz")
o:value("48000", "48000 Hz")
o.default = "48000"
o.rmempty = false

o = s:taboption("output", ListValue, "format", translate("dmix 直通位深"))
o:value("S16_LE", "16 bit")
o:value("S24_LE", "24 bit")
o:value("S32_LE", "32 bit")
o.default = "S16_LE"
o.rmempty = false

o = s:taboption("output", Flag, "resample", translate("启用（plug）按需转换"))
o.default = "1"
o.rmempty = false
o.description = translate("开启：按需用 plug 把音源转换到下面的 dmix 采样率/位深；关闭：完全不转换，音源必须与 dmix 参数完全一致。修改后保存&应用。")
o = s:taboption("output", DummyValue, "_dmxinfo", translate("dmix 直通参数"))
o.rawhtml = true
o.default = ""
function o.cfgvalue(self, section)
	local out = luci.sys.exec("/usr/bin/audiomix-dmxinfo.sh 2>/dev/null") or ""
	return '<div style="white-space:pre-line;line-height:1.7;color:#555;">' .. out .. '</div>'
end

o = s:taboption("output", ListValue, "device", translate("输出设备"))
o.default = "hw:Headset,0"
o.rmempty = false
o.description = translate("由声卡检测动态生成；保存&应用后写入 /etc/asound.conf。")

local audiomix_cards = luci.sys.exec("cat /proc/asound/cards 2>/dev/null") or ""
local audiomix_seen = {}
for num, name in audiomix_cards:gmatch("(%d+) %[([^%]]+)%]") do
    name = name:gsub("%s+$", "")
    if name ~= "Loopback" then
        local dev = "hw:" .. name .. ",0"
        if not audiomix_seen[dev] then
            o:value(dev, string.format("%s（card %s）", name, num))
            audiomix_seen[dev] = true
        end
    end
end
local audiomix_cur = luci.model.uci.cursor():get("audiomix", "main", "device")
if audiomix_cur and audiomix_cur ~= "" and not audiomix_seen[audiomix_cur] then
    o:value(audiomix_cur, audiomix_cur .. "（当前）")
end
function o.write(self, section, value)
    self.map:set(section, "device", value)
    local card = value:match("^hw:(.+),%d+$") or value:match("^hw:(.+),")
    if card and card ~= "" then
        self.map:set(section, "card", card)
    end
end

o = s:taboption("output", DummyValue, "_volume", translate("硬件音量"))
o.rawhtml = true
function o.cfgvalue(self, section)
	local v = luci.sys.exec("/usr/bin/audiomix-volume.sh get 2>/dev/null") or "0"
	v = v:gsub("%s+", "")
	return [[
<input type="range" id="adsp_hwvol" min="0" max="100" value="]] .. v .. [[" style="width:260px;vertical-align:middle;" />
<span id="adsp_hwvol_v">]] .. v .. [[%</span>
<span id="adsp_hwvol_msg" style="margin-left:8px;color:#666;"></span>
<script type="text/javascript">
(function(){
	var slider=document.getElementById('adsp_hwvol');
	var label=document.getElementById('adsp_hwvol_v');
	var msg=document.getElementById('adsp_hwvol_msg');
	var timer=null;
	var hold=false, holdTimer=null;
	function holdFor(ms){
		hold=true;
		clearTimeout(holdTimer);
		holdTimer=setTimeout(function(){ hold=false; poll(); }, ms);
	}
	function setVol(v){
		if(msg) msg.textContent='应用中…';
		var x=new XMLHttpRequest();
		x.open('POST','/cgi-bin/luci/admin/multimedia/audiomix/volume',true);
		x.setRequestHeader('Content-Type','application/x-www-form-urlencoded');
		x.onreadystatechange=function(){ if(x.readyState===4&&msg) msg.textContent=(x.status===200?'已应用':'失败'); };
		x.send('value='+encodeURIComponent(v));
	}
	function poll(){
		if(hold) return;
		var x=new XMLHttpRequest();
		x.open('GET','/cgi-bin/luci/admin/multimedia/audiomix/volstatus?_='+Date.now(),true);
		x.onreadystatechange=function(){
			if(x.readyState!==4||x.status!==200) return;
			try { var r=JSON.parse(x.responseText); if(typeof r.volume==='number'){ slider.value=r.volume; if(label) label.textContent=r.volume+'%'; } } catch(e){}
		};
		x.send();
	}
	if(slider){
		slider.oninput=function(){
			holdFor(1800);
			if(label) label.textContent=this.value+'%';
			clearTimeout(timer);
			var v=this.value;
			timer=setTimeout(function(){ setVol(v); },250);
		};
		slider.onchange=function(){ holdFor(1800); clearTimeout(timer); setVol(this.value); };
		slider.onblur=function(){ holdFor(400); };
	}
	setInterval(poll,2000);
	setTimeout(poll,300);
})();
</script>
]]
end

o = s:taboption("volguard", DummyValue, "_schedule", "")
o.rawhtml = true
function o.cfgvalue(self, section)
	local f = io.open("/usr/share/audiomix/schedule.html", "r")
	local html = f and f:read("*a") or ""
	if f then f:close() end
	local u = require("luci.model.uci").cursor()
	local function g(k, d)
		local v = u:get("audiomix", "main", k)
		if v == nil or v == "" then return d end
		return v
	end
	local slots = {}
	for i = 1, 4 do
		slots[#slots + 1] = string.format(
			'{"i":%d,"en":"%s","start":"%s","end":"%s","volume":"%s","days":"%s","target":"%s"}',
			i, g("vg" .. i .. "_en", "0"), g("vg" .. i .. "_start", ""),
			g("vg" .. i .. "_end", ""), g("vg" .. i .. "_volume", "20"),
			g("vg" .. i .. "_days", "1,2,3,4,5,6,7"), g("vg" .. i .. "_target", "auto"))
	end
	local init = string.format(
		'{"enabled":"%s","safe_enabled":"%s","safe_volume":"%s","slots":[%s]}',
		g("volguard_enabled", "1"), g("safevol_enabled", "1"),
		g("safevol_volume", "10"), table.concat(slots, ","))
	return (html:gsub("__INIT__", init))
end

o = s:taboption("card", DummyValue, "_cardinfo", translate("声卡检测"))
o.rawhtml = true
function o.cfgvalue(self, section)
	return [[
<div id="adsp_cardinfo" style="white-space:pre-line;line-height:1.8;color:#666;">点击“声卡检测”标签后加载…</div>
<script type="text/javascript">
function adspLoadCard(){
	var box=document.getElementById('adsp_cardinfo');
	if(!box) return;
	box.textContent='检测中…';
	var x=new XMLHttpRequest();
	x.open('GET','/cgi-bin/luci/admin/multimedia/audiomix/cardinfo?_='+Date.now(),true);
	x.onreadystatechange=function(){
		if(x.readyState!==4) return;
		if(x.status!==200){ box.textContent='声卡检测失败'; return; }
		try { var r=JSON.parse(x.responseText); box.textContent=r.text || '未检测到 USB 声卡'; }
		catch(e){ box.textContent='声卡检测失败'; }
		if(box.textContent.indexOf('未检测到 USB 声卡')>=0 && !window._adspCardAutoTried){
			window._adspCardAutoTried=true;
			var b=document.getElementById('usb_refresh_btn');
			if(b) setTimeout(function(){ b.click(); },500);
		}
	};
	x.send();
}
var _adspCardTimer=setInterval(function(){
	var el=document.getElementById('cbi-audiomix-main-_cardinfo');
	if(el && el.offsetParent!==null){
		clearInterval(_adspCardTimer);
		adspLoadCard();
	}
},300);
</script>
]]
end

o = s:taboption("card", DummyValue, "_sources", translate("接入音源"))
o.rawhtml = true
function o.cfgvalue(self, section)
	return "Owntone（本地音乐） / AirPlay / GMediaRender（DLNA）"
end

local usb = s:taboption("card", DummyValue, "_usb", translate("USB 声卡恢复"))
usb.rawhtml = true
usb.default = [[
<button type="button" class="cbi-button cbi-button-action" id="usb_refresh_btn">恢复 USB 声卡</button>
<span id="usb_refresh_msg" style="margin-left:8px;color:#666;"></span>
<script type="text/javascript">
function audiomixUsbRefresh() {
	var b=document.getElementById('usb_refresh_btn'), m=document.getElementById('usb_refresh_msg');
	if(!b||b.disabled) return;
	b.disabled=true;
	if(m)m.textContent='正在重新绑定 USB 声卡…';
	var x=new XMLHttpRequest();
	x.open('POST','/cgi-bin/luci/admin/multimedia/audiomix/usb',true);
	x.setRequestHeader('X-Requested-With','XMLHttpRequest');
	x.onreadystatechange=function(){
		if(x.readyState!==4)return;
		b.disabled=false;
		if(m)m.textContent=(x.status===200?'完成，正在刷新':'失败');
		if(x.status===200) setTimeout(function(){location.reload();},1500);
	};
	x.send();
}
document.getElementById('usb_refresh_btn').onclick=audiomixUsbRefresh;
(function(){
	var t=document.body.innerText||'';
	if(t.indexOf('未检测到 USB 声卡')>=0 && !window._audiomixUsbTried){
		window._audiomixUsbTried=true;
		setTimeout(audiomixUsbRefresh,800);
	}
})();
</script>
]]

-- 声卡初始化按钮：固件升级/换声卡/USB 重新枚举后用于重新探测硬件。
-- 该按钮依赖 /usr/bin/audiomix-init.sh；以后改硬件支持逻辑时不要删除。
o = s:taboption("card", DummyValue, "_init", translate("声卡初始化"))
o.rawhtml = true
o.default = [[
<div style="margin-top:6px;">
<button type="button" class="cbi-button cbi-button-action" id="adsp_init_btn">检测并初始化声卡</button>
<span id="adsp_init_msg" style="margin-left:8px;color:#666;"></span>
<script type="text/javascript">
document.getElementById('adsp_init_btn').onclick = function(){
	var b=this,m=document.getElementById('adsp_init_msg');
	if(b.disabled)return; b.disabled=true; if(m)m.textContent='检测中…';
	var x=new XMLHttpRequest(); x.open('POST','/cgi-bin/luci/admin/multimedia/audiomix/init',true);
	x.setRequestHeader('X-Requested-With','XMLHttpRequest');
	x.onreadystatechange=function(){ if(x.readyState!==4)return; b.disabled=false; if(m)m.textContent=(x.status===200?'已初始化，正在刷新':'失败'); if(x.status===200) setTimeout(function(){location.reload();},1200); };
	x.send();
};
</script>
</div>
]]

m.on_commit = function(self)
	luci.sys.call("/usr/bin/audiomix-apply.sh >/tmp/audiomix.log 2>&1")
end

return m