-- Copyright 2020 Lean <coolsnowwolf@gmail.com>
-- Licensed to the public under the Apache License 2.0.

local sys = require "luci.sys"

m = Map("owntone")
m.title = translate("Music Remote Center")
m.description = translate("Music Remote Center is a DAAP (iTunes Remote), MPD (Music Player Daemon) and RSP (Roku) media server.")

-- 1. 正在播放状态框
m:section(SimpleSection).template = "owntone/owntone_status"

-- ==================== 标签页定义 ====================
s = m:section(TypedSection, "owntone")
s.addremove = false
s.anonymous = true

s:tab("playback", translate("播放控制选项"))

local input_rate = s:taboption("playback", DummyValue, "_input_rate", translate("FIFO 输出格式"))
input_rate.rawhtml = true
function input_rate.cfgvalue(self, section)
	return luci.sys.exec("/usr/bin/input-rate.sh 2>/dev/null")
end
s:tab("playlist", translate("定时播放"))
s:tab("basic", translate("基本设置"))
s:tab("advanced", translate("高级设置"))
s:tab("logs",     translate("日志查看"))


-- SOFTVOL 软件音量（asound.conf 里 owntone_vol 控件，紧挨着物理声卡音量）
local softvol = s:taboption("playback", DummyValue, "_softvol_vol", translate("owntone_vol 音量控制"))
softvol.rawhtml = true
softvol.default = [[
<div style="padding: 4px 0 12px 0;">
    <div style="display: flex; align-items: center; gap: 12px; max-width: 400px;">
        <input type="range" id="sv_vol_slider" min="0" max="100" value="50"
               style="flex: 1; cursor: pointer;"
               oninput="document.getElementById('sv_vol_val').innerText = this.value + '%'"
               onchange="window.applySoftvolVolume(this.value)">
        <span id="sv_vol_val" style="font-weight: bold; width: 45px; text-align: right;">--%</span>
    </div>
    <div id="sv_info" style="color: #666; font-size: 13px; margin-top: 6px;">正在读取 owntone_vol 音量...</div>
</div>
<script type="text/javascript">
(function() {
    var base = '/cgi-bin/luci/admin/nas/owntone';

    function paint(res) {
        var s = document.getElementById('sv_vol_slider');
        var v = document.getElementById('sv_vol_val');
        var i = document.getElementById('sv_info');
        if (!s) return;
        if (res && res.available) {
            s.disabled = false;
            s.value = res.volume;
            if (v) v.innerText = res.volume + '%';
            if (i) i.innerHTML = '当前声卡: <b>hw:' + res.card + '</b> | 控制项: <b>owntone_vol</b>（软件音量）';
        } else {
            s.disabled = true;
            if (v) v.innerText = '--%';
            if (i) i.innerHTML = '<span style="color:#c80;">SOFTVOL 控件暂不可用（先播放一次，控件会自动出现）</span>';
        }
    }

    window.loadSoftvolInfo = function() {
        var x = new XMLHttpRequest();
        x.open('GET', base + '/get_softvol', true);
        x.onreadystatechange = function() {
            if (x.readyState === 4 && x.status === 200) {
                try { paint(JSON.parse(x.responseText)); } catch (e) {}
            }
        };
        x.send();
    };

    window.applySoftvolVolume = function(val) {
        var x = new XMLHttpRequest();
        x.open('POST', base + '/set_softvol', true);
        x.setRequestHeader('Content-Type', 'application/x-www-form-urlencoded');
        x.setRequestHeader('X-Requested-With', 'XMLHttpRequest');
        x.onreadystatechange = function() {
            if (x.readyState === 4 && x.status === 200) {
                try {
                    var r = JSON.parse(x.responseText);
                    if (r && !r.success && r.error) alert(r.error);
                } catch (e) {}
            }
        };
        x.send('volume=' + encodeURIComponent(val));
    };

    setTimeout(window.loadSoftvolInfo, 500);
    setInterval(function() {
        var s = document.getElementById('sv_vol_slider');
        if (s && document.activeElement === s) return;
        window.loadSoftvolInfo();
    }, 5000);
})();
</script>
]]

autoplay = s:taboption("playback", Flag, "autoplay", translate("自动播放音乐库"))
autoplay.default = "0"
autoplay.rmempty = false
autoplay.description = translate("Owntone 启动后自动把整个音乐库加入队列并开始播放。")

autoplay_random = s:taboption("playback", Flag, "autoplay_random", translate("随机选曲"))
autoplay_random.default = "0"
autoplay_random.rmempty = false
autoplay_random:depends("autoplay", "1")

autoplay_repeat = s:taboption("playback", Flag, "autoplay_repeat", translate("列表循环"))


autoplay_repeat.default = "0"
autoplay_repeat.rmempty = false
autoplay_repeat:depends("autoplay", "1")

-- ==================== 基本设置 ====================
enable = s:taboption("basic", Flag, "enabled", translate("Enabled"))
enable.default = "0"
enable.rmempty = false

port = s:taboption("basic", Value, "port", translate("Port"))
port.rmempty = false
port.datatype = "port"

db_path = s:taboption("basic", Value, "db_path", translate("Database File Path"))
db_path.default = "/opt/owntone-songs3.db"
db_path.rmempty = false

directories = s:taboption("basic", Value, "directories", translate("Music Directorie Path"))
directories.default = "/opt/music"
directories.rmempty = false

local db_rebuild = s:taboption("basic", DummyValue, "_db_rebuild", "")
db_rebuild.rawhtml = true
db_rebuild.default = [[
<div id="db_rebuild_holder" style="display:none;">
  <button type="button" class="cbi-button cbi-button-reset" id="db_rebuild_btn" onclick="rebuildOwntoneDb()">重建数据库</button>
  <span id="db_rebuild_desc" style="color:#888;font-size:12px;margin-left:8px;">删除 songs.db 后重新扫描，歌曲多时需要几分钟</span>
</div>
<script type="text/javascript">
window.rebuildOwntoneDb = function() {
    if (!confirm('确定删除数据库并重新扫描吗？')) return;
    var btn = document.getElementById('db_rebuild_btn');
    if (!btn) return;
    btn.disabled = true;
    var old = btn.innerText;
    btn.innerText = '重建中...';
    var xhr = new XMLHttpRequest();
    xhr.open('POST', window.owntoneBaseUrl + '/rebuild_db', true);
    xhr.setRequestHeader('X-Requested-With', 'XMLHttpRequest');
    xhr.onreadystatechange = function() {
        if (xhr.readyState !== 4) return;
        btn.disabled = false;
        btn.innerText = old;
        if (xhr.status === 200) {
            alert('已删除数据库并重启服务，正在重新扫描。');
            setTimeout(function(){ location.reload(); }, 1500);
        } else {
            alert('操作失败 (HTTP ' + xhr.status + ')');
        }
    };
    xhr.send();
};
// 把“重建数据库”按钮挪到“数据库文件路径”输入框右边，并隐藏原来那一行
document.addEventListener('DOMContentLoaded', function() {
    var holder = document.getElementById('db_rebuild_holder');
    var btn = document.getElementById('db_rebuild_btn');
    var desc = document.getElementById('db_rebuild_desc');
    if (!holder || !btn) return;

    var inputs = document.querySelectorAll('input[type="text"]');
    var target = null;
    for (var k = 0; k < inputs.length; k++) {
        if (inputs[k].name && inputs[k].name.indexOf('.db_path') !== -1) { target = inputs[k]; break; }
    }
    if (!target) return;

    var field = target.parentNode;
    target.style.verticalAlign = 'middle';
    btn.style.verticalAlign = 'middle';
    btn.style.marginLeft = '8px';
    field.appendChild(btn);
    if (desc) { desc.style.verticalAlign = 'middle'; field.appendChild(desc); }

    var row = holder;
    while (row && ((' ' + (row.className || '') + ' ').indexOf(' cbi-value ') === -1)) { row = row.parentNode; }
    if (row && row.className) { row.style.display = 'none'; }
});
</script>
]]

local dir_picker = s:taboption("basic", DummyValue, "_dir_picker", "")
dir_picker.rawhtml = true
dir_picker.default = [[
<style>
.owntone-dp-overlay {
    position: fixed; top: 0; left: 0; right: 0; bottom: 0;
    background: rgba(0,0,0,0.5); z-index: 9999;
    display: flex; align-items: center; justify-content: center;
}
.owntone-dp-modal {
    background: #fff; border-radius: 6px; width: 90%; max-width: 520px;
    max-height: 80vh; display: flex; flex-direction: column;
    box-shadow: 0 8px 32px rgba(0,0,0,0.25);
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Arial, sans-serif;
}
.owntone-dp-header {
    background: #5b9bd5; color: #fff; padding: 12px 16px;
    border-radius: 6px 6px 0 0; font-weight: bold;
    display: flex; align-items: center; justify-content: space-between;
    font-size: 15px;
}
.owntone-dp-header .close {
    cursor: pointer; font-size: 18px; line-height: 1; opacity: 0.85;
    padding: 0 4px;
}
.owntone-dp-header .close:hover { opacity: 1; }
.owntone-dp-path {
    padding: 10px 16px; background: #f5f7fa; border-bottom: 1px solid #e0e6ed;
    font-size: 13px; color: #333; word-break: break-all;
}
.owntone-dp-path b { color: #5b9bd5; }
.owntone-dp-list {
    flex: 1; overflow-y: auto; padding: 4px 0;
    min-height: 200px; max-height: 55vh;
}
.owntone-dp-item {
    padding: 10px 16px; cursor: pointer; display: flex; align-items: center; gap: 10px;
    font-size: 14px; color: #333; border-bottom: 1px solid #f0f0f0;
}
.owntone-dp-item:hover { background: #eaf2fb; }
.owntone-dp-item .icon { color: #f5b942; font-size: 16px; width: 20px; text-align: center; }
.owntone-dp-item.parent .icon { color: #888; }
.owntone-dp-empty {
    padding: 30px 16px; text-align: center; color: #999; font-size: 13px;
}
.owntone-dp-footer {
    padding: 12px 16px; border-top: 1px solid #e0e6ed;
    display: flex; justify-content: flex-end; gap: 10px;
}
.owntone-dp-footer button {
    padding: 8px 20px; border-radius: 4px; border: none; cursor: pointer;
    font-size: 14px;
}
.owntone-dp-btn-cancel { background: #e0e0e0; color: #333; }
.owntone-dp-btn-cancel:hover { background: #d0d0d0; }
.owntone-dp-btn-select { background: #5cb85c; color: #fff; }
.owntone-dp-btn-select:hover { background: #4cae4c; }
.owntone-dp-trigger {
    margin-left: 8px; padding: 5px 12px; font-size: 12px;
    background: #5b9bd5; color: #fff; border: none; border-radius: 3px;
    cursor: pointer; vertical-align: middle;
}
.owntone-dp-trigger:hover { background: #4a8ac4; }
.owntone-dp-fnwrap {
    margin-left: 10px; display: inline-flex; align-items: center; gap: 6px;
    vertical-align: middle;
}
.owntone-dp-fnwrap label { font-size: 12px; color: #666; }
.owntone-dp-fnwrap input {
    width: 140px; height: 26px; padding: 2px 6px;
    border: 1px solid #ccc; border-radius: 3px; font-size: 13px;
}
</style>

<div id="owntone-dp-overlay" class="owntone-dp-overlay" style="display:none;">
    <div class="owntone-dp-modal">
        <div class="owntone-dp-header">
            <span>📁 选择目录</span>
            <span class="close" onclick="owntoneDpClose()">✕</span>
        </div>
        <div class="owntone-dp-path">当前位置：<b id="owntone-dp-path">/mnt</b></div>
        <div class="owntone-dp-list" id="owntone-dp-list"></div>
        <div class="owntone-dp-footer">
            <button type="button" class="owntone-dp-btn-cancel" onclick="owntoneDpClose()">取消</button>
            <button type="button" class="owntone-dp-btn-select" onclick="owntoneDpSelect()">✓ 选择此目录</button>
        </div>
    </div>
</div>

<script type="text/javascript">
(function() {
    var currentPath = '/mnt';
    var currentTarget = null;
    // ★ 数据库路径拆分状态：目录 + 文件名
    var dpState = { dir: '/mnt', name: 'songs.db' };

    function normalizeStart(val) {
        var p = (val || '').replace(/\/+$/, '');
        if (!p || p.indexOf('/mnt') !== 0) return '/mnt';
        return p;
    }

    // 从 db_path 值解析出 dir + name
    function parseDbPath(val) {
        if (!val) return;
        var m = val.match(/^(.*)\/([^\/]+)$/);
        if (m) {
            dpState.dir  = m[1] || '/mnt';
            dpState.name = m[2] || 'songs.db';
            if (dpState.dir.indexOf('/mnt') !== 0) dpState.dir = '/mnt';
        }
    }

    function getDbInput() {
        var inputs = document.querySelectorAll('input[type="text"]');
        for (var k = 0; k < inputs.length; k++) {
            if (inputs[k].name && inputs[k].name.indexOf('.db_path') !== -1) return inputs[k];
        }
        return null;
    }

    function syncDbInput() {
        var dbInput = getDbInput();
        if (!dbInput) return;
        dbInput.value = dpState.dir.replace(/\/+$/, '') + '/' + dpState.name;
        var fnInput = document.getElementById('owntone_db_filename');
        if (fnInput && fnInput.value !== dpState.name) fnInput.value = dpState.name;
    }

    window.owntoneDpOpen = function(inputEl) {
        currentTarget = inputEl;
        var isDb = inputEl.name && inputEl.name.indexOf('.db_path') !== -1;
        if (isDb) {
            currentPath = dpState.dir;
        } else {
            currentPath = normalizeStart(inputEl.value);
        }
        document.getElementById('owntone-dp-overlay').style.display = 'flex';
        owntoneDpLoad(currentPath);
    };

    window.owntoneDpClose = function() {
        document.getElementById('owntone-dp-overlay').style.display = 'none';
        currentTarget = null;
    };

    window.owntoneDpSelect = function() {
        if (currentTarget) {
            var isDb = currentTarget.name && currentTarget.name.indexOf('.db_path') !== -1;
            if (isDb) {
                // 数据库路径：目录 + 当前文件名
                dpState.dir = currentPath;
                currentTarget.value = currentPath.replace(/\/+$/, '') + '/' + dpState.name;
            } else {
                // 音乐目录：直接用选中的目录
                currentTarget.value = currentPath;
            }
            var evt = document.createEvent('HTMLEvents');
            evt.initEvent('change', true, true);
            currentTarget.dispatchEvent(evt);
        }
        owntoneDpClose();
    };

    window.owntoneDpLoad = function(path) {
        var listEl = document.getElementById('owntone-dp-list');
        var pathEl = document.getElementById('owntone-dp-path');
        listEl.innerHTML = '<div class="owntone-dp-empty">加载中...</div>';

        var xhr = new XMLHttpRequest();
        xhr.open('POST', '/cgi-bin/luci/admin/nas/owntone/browse_dir', true);
        xhr.setRequestHeader('Content-Type', 'application/x-www-form-urlencoded');
        xhr.setRequestHeader('X-Requested-With', 'XMLHttpRequest');
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== 4) return;
            if (xhr.status !== 200) {
                listEl.innerHTML = '<div class="owntone-dp-empty">加载失败 (HTTP ' + xhr.status + ')</div>';
                return;
            }
            var res;
            try { res = JSON.parse(xhr.responseText); }
            catch(e) { listEl.innerHTML = '<div class="owntone-dp-empty">解析响应失败</div>'; return; }
            if (!res.success) {
                listEl.innerHTML = '<div class="owntone-dp-empty">加载失败</div>';
                return;
            }
            currentPath = res.path;
            pathEl.textContent = res.path;

            var html = '';
            if (res.parent) {
                html += '<div class="owntone-dp-item parent" onclick="owntoneDpLoad(\'' +
                    res.parent.replace(/'/g, "\\'") + '\')">' +
                    '<span class="icon">↩</span><span>.. (上级目录)</span></div>';
            }
            if (res.dirs && res.dirs.length > 0) {
                for (var i = 0; i < res.dirs.length; i++) {
                    var name = res.dirs[i];
                    var full = res.path + '/' + name;
                    html += '<div class="owntone-dp-item" onclick="owntoneDpLoad(\'' +
                        full.replace(/'/g, "\\'") + '\')">' +
                        '<span class="icon">📁</span><span>' + name + '</span></div>';
                }
            } else {
                html += '<div class="owntone-dp-empty">（此目录下没有子目录）</div>';
            }
            listEl.innerHTML = html;
        };
        xhr.send('path=' + encodeURIComponent(path));
    };

    // 给 db_path / directories 注入按钮和文件名框
    function attachPickers() {
        var fields = ['db_path', 'directories'];
        for (var i = 0; i < fields.length; i++) {
            var suffix = '.' + fields[i];
            var inputs = document.querySelectorAll('input[type="text"]');
            for (var k = 0; k < inputs.length; k++) {
                var el = inputs[k];
                if (!el.name || el.name.indexOf(suffix) === -1) continue;
                if (el.getAttribute('data-dp-attached') === '1') continue;
                el.setAttribute('data-dp-attached', '1');

                // 初始化 dpState（只对 db_path 做一次）
                if (fields[i] === 'db_path') {
                    parseDbPath(el.value);
                }

                // 加"选择目录"按钮
                var btn = document.createElement('button');
                btn.type = 'button';
                btn.className = 'owntone-dp-trigger';
                btn.textContent = '选择目录';
                (function(inputEl, buttonEl) {
                    buttonEl.onclick = function() { owntoneDpOpen(inputEl); };
                })(el, btn);
                if (el.parentNode) {
                    el.parentNode.insertBefore(btn, el.nextSibling);
                }

                // 对 db_path 再加"文件名"输入框
                if (fields[i] === 'db_path') {
                    var wrap = document.createElement('span');
                    wrap.className = 'owntone-dp-fnwrap';
                    wrap.innerHTML = '<label>文件名：</label>' +
                                     '<input type="text" id="owntone_db_filename">';
                    if (btn.parentNode) {
                        btn.parentNode.insertBefore(wrap, btn.nextSibling);
                    }

                    var fnInput = document.getElementById('owntone_db_filename');
                    if (fnInput) {
                        fnInput.value = dpState.name;
                        // 用户改文件名 -> 更新 db_path
                        fnInput.addEventListener('input', function() {
                            dpState.name = fnInput.value || 'songs.db';
                            syncDbInput();
                        });
                    }

                    // 用户手动改 db_path -> 失焦时同步 dpState 和文件名输入框
                    el.addEventListener('change', function() {
                        parseDbPath(el.value);
                        if (fnInput) fnInput.value = dpState.name;
                    });
                }
            }
        }
    }

    if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', attachPickers);
    } else {
        attachPickers();
    }
    setTimeout(attachPickers, 400);
    setTimeout(attachPickers, 1000);
    setTimeout(attachPickers, 2000);
})();
</script>
]]

-- ===== 自定义播放器名称 =====
player_name = s:taboption("basic", Value, "player_name", translate("播放器名称"))
player_name.default = "My Music on OpenWrt"
player_name.rmempty = false
player_name.description = translate("在 iTunes / iOS Remote 等客户端中显示的库名称。<br><b style='color:#c00;'>注意：请使用英文、数字或拼音，不要使用中文，以免部分旧版客户端出现乱码或配对失败。</b>")

-- ===== MPD 端口 =====
mpd_port = s:taboption("basic", Value, "mpd_port", translate("MPD 端口"))
mpd_port.default = "6600"
mpd_port.datatype = "port"
mpd_port.rmempty = true
mpd_port.description = translate("默认 6600。如果你用 MPD 客户端（如 MPDlux）遥控，可以把它暴露出来，方便修改。设为 0 可禁用 MPD。")

readme = s:taboption("basic", DummyValue, "readme", translate("Readme"))
readme.description = translate("About iOS Remote Pairing: <br />1. Open the web interface <br /> 2. Start iPhone Remote APP, go to Settings, Add Library<br />3. Enter the pair code in the web interface")

local restart_btn = s:taboption("basic", DummyValue, "_restart_btn", translate("重启Owntone服务器"))
restart_btn.rawhtml = true
restart_btn.default = [[
<button type="button" class="cbi-button cbi-button-action" onclick="restartOwntone()">重启 Owntone 服务器</button>
<span id="restart_status" style="margin-left:10px;color:#666;font-size:12px;"></span>
<script type="text/javascript">
function restartOwntone() {
    var status = document.getElementById('restart_status');
    status.innerHTML = '正在重启...';
    var xhr = new XMLHttpRequest();
    xhr.open('POST', '/cgi-bin/luci/admin/nas/owntone/restart_service', true);
    xhr.setRequestHeader('X-Requested-With', 'XMLHttpRequest');
    xhr.onreadystatechange = function() {
        if (xhr.readyState === 4) {
            if (xhr.status === 200) {
                status.innerHTML = '<span style="color:green;">✓ 已重启</span>';
            } else {
                status.innerHTML = '<span style="color:red;">✗ 失败</span>';
            }
        }
    };
    xhr.send();
}
</script>
]]

-- ==================== 高级设置 ====================
local diag = s:taboption("advanced", DummyValue, "_alsa_diag", translate("ALSA 诊断"))
diag.rawhtml = true
diag.cfgvalue = function(self, section)
    local cards = sys.exec("cat /proc/asound/cards 2>/dev/null") or ""
    local ctrls = sys.exec("amixer -c 0 scontrols 2>&1") or ""
    local asound = sys.exec("[ -f /etc/asound.conf ] && cat /etc/asound.conf || echo '(无 asound.conf)'") or ""
    local phys = ""
    for name in cards:gmatch("%d+%s+%[([^%]]+)%]") do
        name = name:gsub("%s+$", "")
        if name ~= "Loopback" then phys = name; break end
    end
    local pctrls = ""
    if phys ~= "" then
        pctrls = sys.exec("amixer -c " .. phys .. " scontrols 2>&1") or ""
    end

    local function esc(s)
        return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
    end

    return string.format([[
<details>
<summary style="cursor:pointer;color:#06c;">点击展开原始输出</summary>
<b>/proc/asound/cards</b>
<pre style="background:#f7f7f7;padding:6px;border:1px solid #ddd;">%s</pre>
<b>amixer -c 0 scontrols</b> <span style="color:#888;">（card 0 是 Loopback 虚拟声卡，通常没有 mixer 控件，空输出是正常的）</span>
<pre style="background:#f7f7f7;padding:6px;border:1px solid #ddd;">%s</pre>
<b>物理声卡：%s / amixer -c %s scontrols</b>
<pre style="background:#f7f7f7;padding:6px;border:1px solid #ddd;">%s</pre>
<b>/etc/asound.conf</b>
<pre style="background:#f7f7f7;padding:6px;border:1px solid #ddd;">%s</pre>
</details>
]], esc(cards), esc(ctrls), esc(phys), esc(phys), esc(pctrls), esc(asound))
end

-- ==================== 日志查看 ====================
refresh_btn = s:taboption("logs", DummyValue, "_refresh_btn")
refresh_btn.rawhtml = true
refresh_btn.default = [[
<div style="margin-bottom:8px;">
  <button type="button" class="cbi-button cbi-button-action"
          onclick="location.reload();">刷新日志</button>
  <span style="margin-left:10px;color:#888;">
    共显示最近 200 行，切换子面板或点击按钮即可刷新
  </span>
</div>
]]

log_view = s:taboption("logs", TextValue, "_log_view", translate("Owntone 运行日志"))
log_view.rows     = 30
log_view.wrap     = "off"
log_view.readonly = true

function log_view.write(self, section, value)
end

function log_view.cfgvalue(self, section)
    local data
    data = sys.exec("[ -f /var/log/owntone.log ] && tail -n 200 /var/log/owntone.log 2>/dev/null")
    if not data or data == "" then
        data = sys.exec("logread -e owntone -e forked-daapd 2>/dev/null | tail -n 200")
    end
    if not data or data == "" then
        data = sys.exec("[ -f /tmp/log/owntone.log ] && tail -n 200 /tmp/log/owntone.log 2>/dev/null")
    end
    if not data or data == "" then
        data = translate("(暂无日志输出，请确认 Owntone 已启动)") .. "\n"
    end

    -- 在常见的技术报错后面补一句人话，避免用户只看到 “error code 500”
    local function annotate(line)
        if line:find("error code 500 (/api/player/play)", 1, true) then
            return line .. "    ← 播放失败：队列是空的，或音乐库正在扫描"
        elseif line:find("error code 500 (/api/player/toggle)", 1, true) then
            return line .. "    ← 播放/暂停失败：队列为空或正在扫描"
        elseif line:find("Error starting playback", 1, true) then
            return line .. "    ← 开始播放失败（不是网络问题，通常是没歌可播或声卡被占用）"
        elseif line:find("Skipping library directory", 1, true) then
            return line .. "    ← 音乐目录不存在或 SD 卡没挂载"
        elseif line:find("Database deadlocked", 1, true)
            or line:find("database table is locked", 1, true) then
            return line .. "    ← 数据库写入冲突，稍等几秒会自动恢复"
        elseif line:find("incompatible database", 1, true)
            or line:find("Database init failed", 1, true) then
            return line .. "    ← 数据库损坏或版本不兼容"
        end
        return line
    end
    data = data:gsub("([^\r\n]+)", annotate)

    return data
end


local plsched = s:taboption("playlist", DummyValue, "_playlist_sched", "")
plsched.rawhtml = true
function plsched.cfgvalue(self, section)
	local f = io.open("/usr/share/owntone/playlist.html", "r")
	local html = f and f:read("*a") or ""
	if f then f:close() end
	local u = require("luci.model.uci").cursor()
	local function g(k, d)
		local v = u:get("owntone", "@owntone[0]", k)
		if v == nil or v == "" then return d end
		return v
	end
	local slots = {}
	for i = 1, 4 do
		slots[#slots + 1] = string.format(
			'{"i":%d,"en":"%s","time":"%s","days":"%s","mdays":"%s","list":"%s","noauto":"%s"}',
			i, g("ps" .. i .. "_en", "0"), g("ps" .. i .. "_time", ""),
			g("ps" .. i .. "_days", ""), g("ps" .. i .. "_mdays", ""),
			g("ps" .. i .. "_list", ""), g("ps" .. i .. "_noautoplay", "1"))
	end
	local init = string.format('{"slots":[%s]}', table.concat(slots, ","))
	return (html:gsub("__INIT__", init))
end

function m.on_commit(self, map)
	luci.sys.call("/etc/init.d/owntone restart >/dev/null 2>&1 &")
end

return m
