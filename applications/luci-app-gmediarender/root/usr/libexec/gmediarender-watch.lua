#!/usr/bin/lua
-- Lightweight headless UPnP auto-download watcher for GMediaRender.
-- Runs under procd alongside gmediarender so casting triggers download + cover + lyrics
-- even when no browser / LuCI page is open. Shares /tmp/gmediarender_last_dl.txt & lock
-- with LuCI controller to prevent duplicate downloads.

local uci = require "luci.model.uci"
local fs  = require "nixio.fs"
local nixio = require "nixio"

local LAST_DL_FILE = "/tmp/gmediarender_last_dl.txt"
local LOCK_DIR     = "/var/lock/gmr_autodl.lock"
local LOG_FILE     = "/tmp/gmediarender_dl.log"

local function exec_read(cmd)
    local f = io.popen(cmd, "r")
    if not f then return "" end
    local out = f:read("*a") or ""
    f:close()
    return out
end

local function shq(s)
    return "'" .. tostring(s or ""):gsub("'", "'\\''") .. "'"
end

local function get_iface_ip(iface)
    local out = exec_read("ip -4 addr show dev " .. shq(iface or "br-lan") .. " 2>/dev/null")
    local ip = out:match("inet (%d+%.%d+%.%d+%.%d+)")
    if ip then return ip end
    local c = uci.cursor()
    return c:get("network", "lan", "ipaddr") or "127.0.0.1"
end

local function upnp_soap(host, port, action, body_inner)
    local xml = '<?xml version="1.0" encoding="utf-8"?>'
        .. '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
        .. '<s:Body><u:' .. action .. ' xmlns:u="urn:schemas-upnp-org:service:AVTransport:1">'
        .. body_inner .. '</u:' .. action .. '></s:Body></s:Envelope>'
    local cmd = string.format(
        "curl -s --connect-timeout 2 -m 3 -X POST http://%s:%d/upnp/control/rendertransport1 "
        .. "-H 'Content-Type: text/xml; charset=\"utf-8\"' "
        .. "-H 'SOAPACTION: \"urn:schemas-upnp-org:service:AVTransport:1#%s\"' "
        .. "--data-binary %s 2>/dev/null",
        host, port, action, shq(xml)
    )
    return exec_read(cmd)
end

local function unescape_xml(s)
    if not s then return "" end
    s = s:gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"'):gsub("&apos;", "'"):gsub("&amp;", "&")
    return s
end

local function sanitize(s)
    if not s then return "" end
    s = s:gsub("[\\/:*?\"<>|]", "_")
    return s:gsub("^%s+", ""):gsub("%s+$", "")
end

local function acquire_lock()
    fs.mkdir("/var/lock")
    if fs.mkdir(LOCK_DIR) then return true end
    -- Clear stale lock older than 15s
    local st = fs.stat(LOCK_DIR)
    if st and st.mtime and (os.time() - st.mtime > 15) then
        fs.rmdir(LOCK_DIR)
        return fs.mkdir(LOCK_DIR) == true
    end
    return false
end

local function release_lock()
    fs.rmdir(LOCK_DIR)
end

local function trigger_download(dir, url, title, artist, cover)
    url = (url or ""):gsub("&amp;", "&")
    cover = (cover or ""):gsub("&amp;", "&")
    if not (dir == "/mnt" or dir:match("^/mnt/")) then return false end
    if not fs.access(dir) then return false end

    local safe_title = sanitize(title)
    local safe_artist = sanitize(artist)
    if safe_title == "暂无播放" or safe_title == "空闲" then safe_title = "" end
    if safe_artist == "-" or safe_artist == "未知艺术家" then safe_artist = "" end

    local filename = ""
    if safe_title ~= "" and safe_artist ~= "" then
        filename = safe_title .. "-" .. safe_artist
    elseif safe_title ~= "" then
        filename = safe_title
    else
        filename = url:match("([^/]+)$") or "download_song"
    end

    local ext = url:gsub("%?.*$", ""):match("%.([%a%d]+)$")
    if not ext or #ext > 4 then ext = "mp3" end
    if not filename:match("%.%w+$") then filename = filename .. "." .. ext end

    local filepath = dir .. "/" .. filename
    local cmd = string.format("( /usr/libexec/gmediarender-dl.sh %s %s %s %s >/dev/null 2>&1 & )",
        shq(url), shq(filepath), shq(cover), shq(LOG_FILE))
    os.execute(cmd)
    return true
end

local function poll_once()
    local c = uci.cursor()
    if c:get("gmediarender", "main", "enabled") ~= "1" then return end
    if c:get("gmediarender", "main", "auto_download") ~= "1" then return end
    local dir = c:get("gmediarender", "main", "download_dir") or ""
    if dir == "" then return end

    local iface = c:get("gmediarender", "main", "interface") or "br-lan"
    local port = tonumber(c:get("gmediarender", "main", "port")) or 49152
    local host = get_iface_ip(iface)

    local tr = upnp_soap(host, port, "GetTransportInfo", "<InstanceID>0</InstanceID>")
    if tr:match("<CurrentTransportState>([^<]+)</CurrentTransportState>") ~= "PLAYING" then
        return
    end

    local pos = upnp_soap(host, port, "GetPositionInfo", "<InstanceID>0</InstanceID>")
    local streamurl = pos:match("<TrackURI>([^<]*)</TrackURI>") or ""
    local raw_meta  = pos:match("<TrackMetaData>([^<]*)</TrackMetaData>") or ""
    local meta      = unescape_xml(raw_meta)

    local title    = meta:match("<dc:title>([^<]*)</dc:title>") or ""
    local artist   = meta:match("<dc:creator>([^<]*)</dc:creator>") or meta:match("<upnp:artist[^>]*>([^<]*)</upnp:artist>") or ""
    local albumart = meta:match("<upnp:albumArtURI[^>]*>([^<]*)</upnp:albumArtURI>") or ""

    if streamurl == "" or not streamurl:match("^https?://") then
        streamurl = meta:match("<res[^>]*>([^<]+)</res>") or ""
    end
    if streamurl == "" or not streamurl:match("^https?://") then
        local mi = upnp_soap(host, port, "GetMediaInfo", "<InstanceID>0</InstanceID>")
        local cur_uri = mi:match("<CurrentURI>([^<]*)</CurrentURI>") or ""
        local cur_meta = unescape_xml(mi:match("<CurrentURIMetaData>([^<]*)</CurrentURIMetaData>") or "")
        if cur_uri:match("^https?://") then
            streamurl = cur_uri
        else
            streamurl = cur_meta:match("<res[^>]*>([^<]+)</res>") or ""
        end
        if title == "" then title = cur_meta:match("<dc:title>([^<]*)</dc:title>") or "" end
        if artist == "" then artist = cur_meta:match("<dc:creator>([^<]*)</dc:creator>") or "" end
        if albumart == "" then albumart = cur_meta:match("<upnp:albumArtURI[^>]*>([^<]*)</upnp:albumArtURI>") or "" end
    end

    -- Normalize URL before deduplication so &amp; vs & doesn't double-trigger
    local norm_url = streamurl:gsub("&amp;", "&"):gsub("%s+$", "")
    if not norm_url:match("^https?://") then return end

    if not acquire_lock() then return end
    local ok_err, err = pcall(function()
        local last_url = ""
        if fs.access(LAST_DL_FILE) then
            last_url = (fs.readfile(LAST_DL_FILE) or ""):gsub("&amp;", "&"):gsub("%s+$", "")
        end
        if norm_url ~= last_url then
            fs.writefile(LAST_DL_FILE, norm_url)
            trigger_download(dir, norm_url, title, artist, albumart)
        end
    end)
    release_lock()
end

-- Initial short delay on service boot
nixio.nanosleep(3, 0)
while true do
    pcall(poll_once)
    nixio.nanosleep(3, 0)
end
