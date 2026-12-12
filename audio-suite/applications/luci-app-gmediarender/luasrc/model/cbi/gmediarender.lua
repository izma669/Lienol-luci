local m, s, o

m = Map("gmediarender", "GR_DLNA音频接收器",
    "GMediaRender 是一个 UPnP/DLNA 音频渲染器，可以将手机或电脑上的音频推送到此设备播放。")

local st = m:section(SimpleSection)
st.template = "gmediarender/status"

s = m:section(NamedSection, "main", "gmediarender")
s.anonymous = true
s.addremove = false

s:tab("settings", "基本设置")
s:tab("cover", "封面下载")
s:tab("lyrics", "歌词下载")
s:tab("logs", "日志查看")

o = s:taboption("settings", Flag, "enabled", "启用服务")
o.default = "0"
o.rmempty = false

o = s:taboption("settings", Value, "friendly_name", "设备名称",
    "在 DLNA 客户端中显示的名称")
o.default = "OpenWrt-Speaker"
o.rmempty = false

o = s:taboption("settings", Value, "interface", "监听接口",
    "绑定的 IP 地址或网卡名（如 br-lan 或 192.168.1.1）")
o.default = "br-lan"
o.rmempty = false

o = s:taboption("settings", Value, "port", "端口",
    "UPnP 事件端口（默认 49152）")
o.datatype = "port"
o.default = "49152"
o.rmempty = false

o = s:taboption("settings", Flag, "auto_download", "播放时自动下载",
    "当检测到开始播放新歌曲时，自动将其下载到指定目录，同时下载封面并内嵌到音乐文件。支持 MP3、FLAC、M4A（WAV、OGG、APE 等格式无法写入封面，会自动跳过封面嵌入，歌曲照常下载）")
o.default = "0"
o.rmempty = false

o = s:taboption("settings", Value, "download_dir", "下载歌曲存放位置",
    "下载歌曲的默认保存路径，请确保目录已挂载且有足够空间")
o.default = "/mnt/mmcblk0p1/music"
o.rmempty = false

o = s:taboption("settings", Flag, "cover_skip_existing", "检测已内置封面（大小相同则跳过）",
    "下载前检查下载目录中同名文件：如果里面已内置封面、且大小与本次要下载的封面相同，就跳过下载和嵌入")
o.default = "1"
o.rmempty = false
o:depends("auto_download", "1")

o = s:taboption("settings", DummyValue, "_dirpicker", "")
o.template = "gmediarender/dirpicker"

o = s:taboption("settings", Button, "_reload", "重载服务")
o.inputtitle = "立即重载"
o.inputstyle = "apply"
o.write = function()
    luci.sys.call("/etc/init.d/gmediarender restart >/dev/null 2>&1")
end

o = s:taboption("cover", DummyValue, "_cover_hint", "")
o.rawhtml = true
o.value = "封面下载行为由「基本设置」里的“播放时自动下载”和“检测已内置封面”控制。"

o = s:taboption("cover", DummyValue, "_cover_note", "")
o.rawhtml = true
o.value = "封面嵌入检测封装需要 ffmpeg、ffprobe，支持 MP3 / FLAC / M4A；WAV / OGG / APE 无法写入封面时会跳过封面，歌曲照常下载。"

o = s:taboption("lyrics", Flag, "lyric_enabled", "启用歌词下载")
o.default = "1"
o.rmempty = false
o.description = "关闭后下载歌曲时不再匹配歌词。"

o = s:taboption("lyrics", ListValue, "lyric_mode", "写入方式")
o:value("embed", "嵌入到歌曲文件（推荐）")
o:value("lrc", "只保存同名 .lrc")
o:value("both", "两者都要")
o.default = "embed"
o.rmempty = false

o = s:taboption("lyrics", MultiValue, "lyric_servers", "启用的服务器",
    "勾选要使用的预设服务器。")
o.default = { "lrclib", "kuwo", "netease" }
o.rmempty = false
o.widget = "checkbox"
o:value("lrclib", "LRCLIB（公开免费，含时间轴）")
o:value("kuwo", "酷我（国内，含时间轴）")
o:value("netease", "网易云（国内，含时间轴）")

o = s:taboption("lyrics", Value, "lyric_order", "尝试顺序",
    "逗号分隔，例如 lrclib,kuwo,netease；留空按勾选顺序。")
o.default = "lrclib,kuwo,netease"
o.rmempty = true

o = s:taboption("lyrics", Value, "lyric_tolerance", "时长容差（秒）",
    "多个候选时选时长最接近的；差值过大（超 4 倍容差或 30 秒）则放弃。")
o.datatype = "uinteger"
o.default = "8"
o.rmempty = true

o = s:taboption("lyrics", DynamicList, "lyric_custom", "自定义服务器",
    "每行一个 URL 模板，作为补充源。")
o.placeholder = "https://example.com/lyric?title={title}&artist={artist}"
o.description = "占位符：{title} {artist}（自动 URL 编码）、{title_raw} {artist_raw}（不编码）。"

o = s:taboption("lyrics", Button, "_scan", "扫描现有歌曲")
o.inputtitle = "扫描现有歌曲"
o.inputstyle = "apply"
o.write = function()
    luci.sys.call("(/usr/libexec/gmediarender-lyric.lua --scan >/dev/null 2>&1 &)")
end

o = s:taboption("lyrics", DummyValue, "_lyrics_hint", "")
o.rawhtml = true
o.value = "日志：/tmp/gmediarender-lyric.log　|　文件名按「歌名-歌手」解析。"

o = s:taboption("logs", DummyValue, "_logs", "")
o.template = "gmediarender/logs_content"

return m
