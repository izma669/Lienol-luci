#!/usr/bin/lua
-- SSDP 广播代理：把公网 DLNA 服务器“广播”到本机局域网
-- 配置 /etc/config/remotebroadcast：
--   config relay 'main'
--       option enabled '1'
--   config server 'remote'
--       option name '远程DLNA'
--       option location 'http://host:8200/rootDesc.xml'
--       option interval '600'

local nixio = require "nixio"

local MULTI = "239.255.255.250"
local PORT = 1900
local SERVER_HDR = "Linux/4.14 UPnP/1.0 DLNADOC/1.50"

local function shq(s) return "'" .. tostring(s):gsub("'", "'\\''") .. "'" end

local function sh(cmd)
    local f = io.popen(cmd)
    if not f then return "" end
    local v = f:read("*a") or ""
    f:close()
    return v
end

local function uci_get(sec, opt)
    return (sh("uci -q get remotebroadcast." .. sec .. "." .. opt .. " 2>/dev/null"):gsub("%s+$", ""))
end

local function uci_show(section_type)
    local out = {}
    for line in sh("uci -q show remotebroadcast 2>/dev/null"):gmatch("[^\n]+") do
        local t, k, v = line:match("^remotebroadcast%.([^.]+)%.([^=]+)=(.*)$")
        if t and k then
            local sname, opt = t, k
            local optname = opt:gsub("^%d+$", "")
        end
    end
    return out
end

-- 读取配置：/etc/config/remotebroadcast（独立插件）
local function mget(opt, default)
    local f = io.popen("uci -q get remotebroadcast.config." .. opt .. " 2>/dev/null")
    if not f then return default end
    local v = f:read("*a") or ""
    f:close()
    v = v:gsub("%s+$", "")
    if v == "" then return default end
    return v
end

local function uget(sec, opt, default)
    local f = io.popen("uci -q get remotebroadcast." .. sec .. "." .. opt .. " 2>/dev/null")
    if not f then return default end
    local v = f:read("*a") or ""
    f:close()
    v = v:gsub("%s+$", "")
    if v == "" then return default end
    return v
end

-- 读取所有 config relay 段
local function uci_list(opt)
    local out = {}
    local f = io.popen("uci -q get remotebroadcast.config." .. opt .. " 2>/dev/null")
    if not f then return out end
    local raw = f:read("*a") or ""
    f:close()
    for w in raw:gmatch("%S+") do out[#out + 1] = w end
    return out
end

local function uget(sec, opt, default)
    local f = io.popen("uci -q get remotebroadcast." .. sec .. "." .. opt .. " 2>/dev/null")
    if not f then return default end
    local v = f:read("*a") or ""
    f:close()
    v = v:gsub("%s+$", "")
    if v == "" then return default end
    return v
end

local function load_servers()
    local list = {}

    -- 1) config relay 段（一行一台）
    local raw = sh("uci -q show remotebroadcast 2>/dev/null")
    for line in raw:gmatch("[^\n]+") do
        local sec, typ = line:match("^remotebroadcast%.([^=]+)=(%w+)$")
        if sec and typ == "server" then
            local url = uget(sec, "url", "")
            if uget(sec, "enabled", "1") ~= "0" and url ~= "" then
                list[#list + 1] = {
                    section = sec,
                    location = url,
                    local_port = tonumber(uget(sec, "port", "0")) or 0,
                    dnat = uget(sec, "dnat", "1"),
                    interval = 600,
                }
            end
        end
    end
    if #list > 0 then return list end

    -- 2) 端口列表 + 地址列表
    local function ulist(opt)
        local out = {}
        local f = io.popen("uci -q get remotebroadcast.config." .. opt .. " 2>/dev/null")
        if not f then return out end
        local v = f:read("*a") or ""
        f:close()
        for w in v:gmatch("%S+") do out[#out + 1] = w end
        return out
    end
    local ports, urls = ulist("relay_ports"), ulist("relay_urls")
    if #urls > 0 then
        for i, url in ipairs(urls) do
            list[#list + 1] = { location = url, local_port = tonumber(ports[i] or "") or 0, interval = 600 }
        end
        return list
    end

    -- 3) 兼容 url|port 单行
    for _, w in ipairs(ulist("relay_servers")) do
        local url, lp = w:match("^(.-)%|(%d+)$")
        if url and url ~= "" then
            list[#list + 1] = { location = url, local_port = tonumber(lp) or 0, interval = 600 }
        end
    end
    return list
end

local function http_get(url, timeout)
    local body = sh("curl -fsSL --connect-timeout 5 --max-time " .. tostring(timeout or 10) .. " " .. shq(url) .. " 2>/dev/null")
    if body == "" then return nil end
    return body
end

local function probe(srv)
    local body = http_get(srv.location, 10)
    if not body then return false end
    local udn = body:match("<UDN>([^<]+)</UDN>") or body:match("<UDN[^>]*>([^<]+)</UDN>")
    if not udn or udn == "" then return false end
    srv.udn = udn
    srv.uuid = udn:gsub("^uuid:", "")
    srv.devicetype = body:match("<deviceType>([^<]+)</deviceType>") or "urn:schemas-upnp-org:device:MediaServer:1"
    srv.friendly = body:match("<friendlyName>([^<]+)</friendlyName>") or srv.name
    srv.types = {
        "upnp:rootdevice",
        "uuid:" .. srv.uuid,
        srv.devicetype,
    }

    -- 记录远端 IP（用于端口映射）
    local rip = sh("curl -s -o /dev/null -w '%{remote_ip}' --max-time 5 " .. shq(srv.location) .. " 2>/dev/null")
    rip = (rip or ""):gsub("%s+$", "")
    if rip ~= "" then srv.remote_ip = rip end
    return true
end

-- 每台服务器：本地IP:本地端口 -> 远端IP:远端端口；本地IP不是路由器地址时自动加别名
-- 通过 Browse 探测远端在媒体地址里使用的 base（它自己的内网 IP:端口）
local function probe_base(srv)
    local soap = '<?xml version="1.0"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body><u:Browse xmlns:u="urn:schemas-upnp-org:service:ContentDirectory:1"><ObjectID>0</ObjectID><BrowseFlag>BrowseMetadata</BrowseFlag><Filter>*</Filter><StartingIndex>0</StartingIndex><RequestedCount>1</RequestedCount><SortCriteria></SortCriteria></u:Browse></s:Body></s:Envelope>'
    local ctl = srv.location:gsub("/rootDesc%.xml$", "/ctl/ContentDir")
    local f = io.open("/tmp/remotebroadcast-soap.xml", "w")
    if not f then return nil end
    f:write(soap); f:close()

    local out = sh("curl -s --max-time 8 -X POST " .. shq(ctl) ..
        " -H 'Content-Type: text/xml; charset=\"utf-8\"'" ..
        " -H 'SOAPAction: \"urn:schemas-upnp-org:service:ContentDirectory:1#Browse\"'" ..
        " --data-binary @/tmp/remotebroadcast-soap.xml 2>/dev/null")
    os.remove("/tmp/remotebroadcast-soap.xml")
    if out == "" then return nil end

    local ip, port = out:match("http://([%d%.]+):(%d+)/")
    if ip then return ip, tonumber(port) end
    return nil
end

local function install_dnat(servers, lan_ip)
    local chain = "SSDPRELAY"
    sh("iptables -t nat -N " .. chain .. " 2>/dev/null")
    sh("iptables -t nat -F " .. chain .. " 2>/dev/null")

    for _, parent in ipairs({ "PREROUTING", "OUTPUT" }) do
        local has = sh("iptables -t nat -S " .. parent .. " 2>/dev/null | grep -c -- '-j " .. chain .. "'")
        if (has:gsub("%s", "") == "0") then
            sh("iptables -t nat -A " .. parent .. " -j " .. chain .. " 2>/dev/null")
        end
    end

    -- br-lan 的掩码位数（用于添加别名地址）
    local prefix = (sh("ip -4 addr show dev br-lan 2>/dev/null | awk '/inet /{print $2}' | cut -d/ -f2 | head -1"):gsub("%s+$", ""))
    if prefix == "" then prefix = "24" end

    local lg = io.open("/tmp/remotebroadcast.log", "a")
    for _, srv in ipairs(servers) do
        local host, rport = srv.location:match("^https?://([^/:]+):(%d+)")
        if not host then
            host = srv.location:match("^https?://([^/]+)")
            rport = "80"
        end
        local rip = ""
        if host then
            rip = (sh("curl -s -o /dev/null -w '%{remote_ip}' --max-time 5 " .. shq(srv.location) .. " 2>/dev/null") or ""):gsub("%s+$", "")
        end

        if srv.dnat == "0" then
            -- 关闭 DNAT：直接广播远端公网地址，用于测试远程直连
            srv.announce = srv.location
            srv.remote_ip = rip
            if lg then
                lg:write(string.format("%s 直连模式 %s（不加端口映射）\n", os.date("%F %T"), srv.location))
            end
        elseif rip ~= "" and host then
            rport = tostring(rport or 80)

            -- 远端在媒体地址里用的 base（它自己的内网 IP:端口），优先按它映射
            local base_ip, base_port = probe_base(srv)
            if base_ip then
                srv.advertised_ip = base_ip
                srv.advertised_port = base_port or tonumber(rport)
            end

            local lip = (srv.local_ip ~= "" and srv.local_ip) or srv.advertised_ip or lan_ip
            local lport = (srv.local_port and srv.local_port > 0) and srv.local_port
                          or srv.advertised_port or tonumber(rport)

            -- 本地 IP 不是路由器主地址时，加到 br-lan 上
            if lip ~= lan_ip then
                local has_ip = sh("ip -4 addr show dev br-lan 2>/dev/null | grep -c 'inet " .. lip .. "/'")
                if (has_ip:gsub("%s", "") == "0") then
                    sh("ip addr add " .. lip .. "/" .. prefix .. " dev br-lan 2>/dev/null")
                end
            end

            sh("iptables -t nat -A " .. chain .. " -d " .. lip .. " -p tcp --dport " .. tostring(lport) ..
               " -j DNAT --to-destination " .. rip .. ":" .. rport .. " 2>/dev/null")
            sh("iptables -t nat -C POSTROUTING -p tcp -d " .. rip .. " --dport " .. rport ..
               " -j MASQUERADE 2>/dev/null || iptables -t nat -A POSTROUTING -p tcp -d " .. rip ..
               " --dport " .. rport .. " -j MASQUERADE 2>/dev/null")

            srv.remote_ip = rip
            srv.announce = "http://" .. lip .. ":" .. tostring(lport) .. "/rootDesc.xml"
            if lg then
                lg:write(string.format("%s 映射 %s:%s -> %s:%s\n", os.date("%F %T"), lip, tostring(lport), rip, rport))
            end
        else
            srv.announce = nil
            if lg then
                lg:write(string.format("%s 跳过（远端不可达） %s\n", os.date("%F %T"), srv.location))
            end
        end
    end
    if lg then lg:close() end
end

-- Firewall reloads can flush the SSDPRELAY chain. Check it periodically and
-- rebuild the DNAT rules without restarting the SSDP daemon.
local function nat_ok()
    local n = (sh("iptables -t nat -S SSDPRELAY 2>/dev/null | grep -c '^-A SSDPRELAY'"):gsub("%s", ""))
    if n == "" or n == "0" then return false end
    for _, parent in ipairs({ "PREROUTING", "OUTPUT" }) do
        local j = (sh("iptables -t nat -S " .. parent .. " 2>/dev/null | grep -c -- '-j SSDPRELAY'"):gsub("%s", ""))
        if j == "" or j == "0" then return false end
    end
    return true
end

local function send_notify(sock, srv, nts)
    for _, nt in ipairs(srv.types) do
        local msg = table.concat({
            "NOTIFY * HTTP/1.1",
            "HOST: " .. MULTI .. ":" .. PORT,
            "CACHE-CONTROL: max-age=1800",
            "LOCATION: " .. (srv.announce or srv.location),
            "NT: " .. nt,
            "NTS: " .. nts,
            "SERVER: " .. SERVER_HDR,
            "USN: " .. srv.udn .. "::" .. nt,
            "",
            "",
        }, "\r\n")
        sock:sendto(msg, MULTI, PORT)
    end
end

local function http_date()
    return os.date("!%a, %d %b %Y %H:%M:%S GMT")
end

local function reply_search(sock, srv, st, ip, port)

    if st ~= "ssdp:all" and st ~= srv.types[1] and st ~= srv.types[2] and st ~= srv.types[3] then
        return false
    end
    local answers = {}
    if st == "ssdp:all" then
        answers = srv.types
    else
        answers = { st }
    end
    local sent = false
    for _, a in ipairs(answers) do
        local msg = table.concat({
            "HTTP/1.1 200 OK",
            "CACHE-CONTROL: max-age=1800",
            "DATE: " .. http_date(),
            "EXT:",
            "LOCATION: " .. (srv.announce or srv.location),
            "SERVER: " .. SERVER_HDR,
            "ST: " .. a,
            "USN: " .. srv.udn .. "::" .. a,
            "",
            "",
        }, "\r\n")
        local n = sock:sendto(msg, ip, port)
        if n then
            local lg = io.open("/tmp/remotebroadcast.log", "a")
            if lg then lg:write(os.date("%F %T").." 应答 "..a.." -> "..tostring(ip)..":"..tostring(port).."\n"); lg:close() end
        end
        sent = true
    end
    return sent
end

local function bye()
    local servers = load_servers()
    if #servers == 0 then return end
    local sock = nixio.socket("inet", "dgram")
    sock:setsockopt("ip", "multicast_ttl", 2)
    local lip = (sh("ip -4 addr show dev br-lan 2>/dev/null | awk '/inet /{print $2}' | cut -d/ -f1"):gsub("%s+$", ""))
    -- nixio 的 IP_MULTICAST_IF 必须传 (组播地址, 接口地址)；只传接口地址时
    -- 内核会走默认路由（pppoe-wan），局域网收不到 SSDP NOTIFY。
    if lip ~= "" then pcall(function() sock:setsockopt("ip", "multicast_if", MULTI, lip) end) end
    for _, srv in ipairs(servers) do
        probe(srv)
        send_notify(sock, srv, "ssdp:byebye")
    end
    sock:close()
end

local function main()
    local servers = load_servers()
    local lf0 = io.open("/tmp/remotebroadcast.log","a")
    if lf0 then lf0:write(os.date("%F %T").." 启动，服务器数="..#servers.."\n"); lf0:close() end
    if #servers == 0 then
        os.exit(0)
    end

    for _, srv in ipairs(servers) do
        if not probe(srv) then
            -- 远端不可达时退出，让 procd 稍后重启
            os.exit(1)
        end
    end

    -- 取内网接口地址（默认 br-lan），多播必须从它发出
    local lan_ip = (sh("ip -4 addr show dev br-lan 2>/dev/null | awk '/inet /{print $2}' | cut -d/ -f1"):gsub("%s+$", ""))
    if lan_ip == "" then lan_ip = (sh("ip -4 addr show 2>/dev/null | awk '/inet /&&!/127.0.0.1/{print $2}' | cut -d/ -f1 | head -1"):gsub("%s+$", "")) end

    install_dnat(servers, lan_ip)

    local sock = nixio.socket("inet", "dgram")
    sock:setsockopt("socket", "reuseaddr", 1)
    sock:setsockopt("ip", "multicast_ttl", 2)
    sock:setsockopt("ip", "multicast_loop", 1)
    if lan_ip ~= "" then
    -- nixio 的 IP_MULTICAST_IF 必须传 (组播地址, 接口地址)；只传接口地址时
    -- 内核会走默认路由（pppoe-wan），局域网收不到 SSDP NOTIFY。
        pcall(function() sock:setsockopt("ip", "multicast_if", MULTI, lan_ip) end)
    end
    sock:setsockopt("ip", "add_membership", MULTI, lan_ip ~= "" and lan_ip or "0.0.0.0")
    sock:bind("0.0.0.0", PORT)
    sock:setblocking(false)


    -- 启动即广播一次
    for _, srv in ipairs(servers) do send_notify(sock, srv, "ssdp:alive") end
    local lf_start = io.open("/tmp/remotebroadcast.log", "a")
    if lf_start then lf_start:write(os.date("%F %T") .. " 广播 alive，服务器数=" .. #servers .. "\n"); lf_start:close() end

    local last = os.time()
    local last_nat = 0
    -- SSDP alive 间隔：10 秒。SSDP 是局域网发现协议，必须短间隔刷新；
    -- 原 600 秒间隔会让 Windows/DLNA 客户端把服务器缓存过期后移除。
    local smallest = 10
    for _, srv in ipairs(servers) do
        if srv.interval < smallest then smallest = srv.interval end
    end

    while true do
        local data, ip, port = sock:recvfrom(4096)
        while data do

            if data:sub(1, 8):upper() == "M-SEARCH" then
                local st = data:match("\r\n[Ss][Tt]:%s*([^\r\n]+)") or data:match("^[Ss][Tt]:%s*([^\r\n]+)")
                if st then
                    st = st:gsub("%s+$", "")
                    do
                        local lg = io.open("/tmp/remotebroadcast.log", "a")
                        if lg then
                            lg:write(string.format("%s 搜索 %s 来自 %s (UA=%s)\n", os.date("%F %T"),
                                st, tostring(ip), tostring(data:match("USER%-AGENT:%s*([^\r\n]+)"))))
                            lg:close()
                        end
                    end
                    for _, srv in ipairs(servers) do
                        reply_search(sock, srv, st, ip, port)
                    end
                end
            end
            data, ip, port = sock:recvfrom(4096)
        end
        nixio.nanosleep(0, 200000000)

        if os.time() - last >= smallest then
            for _, srv in ipairs(servers) do send_notify(sock, srv, "ssdp:alive") end
            last = os.time()
            local lf_alive = io.open("/tmp/remotebroadcast.log", "a")
            if lf_alive then lf_alive:write(os.date("%F %T") .. " 广播 alive，服务器数=" .. #servers .. "\n"); lf_alive:close() end
            -- 顺带刷新一次 description（IP/端口可能变）
            for _, srv in ipairs(servers) do
                if not probe(srv) then
                    local lf_fail = io.open("/tmp/remotebroadcast.log", "a")
                    if lf_fail then lf_fail:write(os.date("%F %T") .. " 远端描述探测失败 " .. tostring(srv.location) .. "\n"); lf_fail:close() end
                end
            end
        end

        -- A firewall reload/restart removes the custom nat chain. Rebuild it
        -- within 30 seconds so the advertised SSDP server does not vanish.
        if os.time() - last_nat >= 30 then
            if not nat_ok() then
                install_dnat(servers, lan_ip)
                local lf_nat = io.open("/tmp/remotebroadcast.log", "a")
                if lf_nat then lf_nat:write(os.date("%F %T") .. " 重新安装 DNAT 映射\n"); lf_nat:close() end
            end
            last_nat = os.time()
        end
    end
end

if arg[1] == "--bye" then bye() else main() end
