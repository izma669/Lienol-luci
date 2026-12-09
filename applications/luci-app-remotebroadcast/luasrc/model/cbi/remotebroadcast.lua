local m = Map("remotebroadcast", translate("远程广播"),
	translate("把远端服务以本地设备形式广播给内网设备（SSDP 广播代理，独立服务）。"))

local probe_url = luci.dispatcher.build_url("admin", "services", "remotebroadcast_probe") or
	"/cgi-bin/luci/admin/services/remotebroadcast_probe"

local g = m:section(NamedSection, "main", "relay", translate("全局设置"))
g.anonymous = true
g.addremove = false

local o = g:option(Flag, "enabled", translate("启用远程广播"))
o.default = "1"
o.rmempty = false
o.description = translate("关闭后停止广播和端口映射")

-- 探测脚本（页面内一次，给每行的「探测」按钮使用）
local probe_js = [[
<style>input[name$=".url"]{width:100% !important;box-sizing:border-box;}input[name$=".port"]{width:90px !important;box-sizing:border-box;}</style>
<script type="text/javascript">
function rbProbe(btn){
	var tr = btn;
	while (tr && tr.tagName !== 'TR') tr = tr.parentNode;
	var msg = tr ? tr.querySelector('.rb-probe-msg') : null;
	var inp = tr ? tr.querySelector('input[name$=".url"]') : null;
	if (!inp) return;
	btn.disabled = true;
	if (msg) { msg.style.color = '#666'; msg.textContent = '探测中…'; }
	var x = new XMLHttpRequest();
	x.open('POST', ']] .. probe_url .. [[', true);
	x.setRequestHeader('Content-Type', 'application/x-www-form-urlencoded');
	x.onreadystatechange = function(){
		if (x.readyState !== 4) return;
		btn.disabled = false;
		var r = {};
		try { r = JSON.parse(x.responseText); } catch (e) {}
		if (!msg) return;
		if (r && r.ok) {
			msg.style.color = '#1a7f37';
			if (r.url) { inp.value = r.url; }
			var s = '已找到描述文件';
			if (r.name) s += '：' + r.name;
			if (r.ip) s += ' ' + r.ip;
			msg.textContent = s;
		} else {
			msg.style.color = '#c00';
			msg.textContent = (r && r.msg) ? r.msg : '探测失败';
		}
	};
	x.send('url=' + encodeURIComponent(inp.value));
}
</script>
]]

o = g:option(DummyValue, "_probe_script")
o.rawhtml = true
o.default = probe_js
o.cfgvalue = function(self, section) return probe_js end

local s = m:section(TypedSection, "server", translate("远程服务"),
	translate("每行一条。本地端口必须等于远端监听端口。"))
s.anonymous = true
s.addremove = true
s.template = "cbi/tblsection"

o = s:option(Flag, "enabled", translate("启用"))
o.default = "1"
o.rmempty = false

o = s:option(Flag, "dnat", translate("DNAT"))
o.default = "1"
o.rmempty = false

o = s:option(Value, "port", translate("本地端口"))
o.placeholder = "8200"
o.datatype = "port"
o.rmempty = true

o = s:option(Value, "url", translate("远程描述地址"))
o.placeholder = "http://host:8200/rootDesc.xml"
o.rmempty = false

o = s:option(DummyValue, "_probe", translate("探测"))
o.rawhtml = true
o.cfgvalue = function(self, section)
	return '<button type="button" class="cbi-button" onclick="rbProbe(this)">探测</button>' ..
		'<span class="rb-probe-msg" style="display:block;margin-top:3px;font-size:12px;color:#666;"></span>'
end

function m.on_after_commit(self)
	luci.sys.call("/etc/init.d/remotebroadcast restart >/dev/null 2>&1")
end

return m
