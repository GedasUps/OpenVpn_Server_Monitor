#!/usr/bin/env lua

local ubus = require("ubus")
local uloop = require("uloop")
local socket = require("socket")


-- Get arguments: server name and port
local INSTANCE_NAME = arg[1] or "server"
local MANAGEMENT_PORT = tonumber(arg[2]) or 5555

-- === Configuration ===
local CONFIG = {
    host = "127.0.0.1",
    port = MANAGEMENT_PORT,
    check_interval = 500,
}

print(string.format("[INFO] Starting monitor for OpenVPN instance '%s' on port %d",
    INSTANCE_NAME, CONFIG.port))

local vpn = {
    sock = nil,
    clients = {},
}

function vpn.connect()
    local s, err = socket.tcp()
    if not s then
        print("[ERROR] Socket creation failed: " .. tostring(err))
        return nil, err
    end
    s:settimeout(5)
    local ok, err = s:connect(CONFIG.host, CONFIG.port)
    if not ok then
        print("[ERROR] Connection failed: " .. tostring(err))
        return nil, err
    end

    -- read initial banner lines
    s:settimeout(0.5)
    while true do
        local line = s:receive()
        if not line then break end
    end

    -- enable management notifications
    s:settimeout(0.1)
    s:send("state on\n")
    s:send("log on all\n")
    print("[INFO] Connected to OpenVPN management interface.")
    return s
end

function vpn.kick_client(name)
    if not vpn.sock then
        print("[ERROR] Not connected to OpenVPN")
        return { success = false, error = "not connected" }
    end

    print("[INFO] Kicking client: " .. name)
    vpn.sock:send("kill " .. name .. "\n")
    socket.sleep(0.1)

    local response = vpn.sock:receive()
    response = vpn.sock:receive()
    if response and string.find(response, "not found") then
        return { success = false, error = "no such client" }
    end
    print("[DEBUG] Kick response: " .. tostring(response))
    return { success = true, message = "kick command sent" }
end

function vpn.list_clients()
    if not vpn.sock then
        print("[ERROR] Not connected to OpenVPN")
        return { clients = {}, error = "not connected" }
    end

    print("[INFO] Requesting client list...")
    vpn.sock:send("status 2\n")
    socket.sleep(0.3)

    local clients = {}
    local in_client_list = false

    while true do
        local line, err = vpn.sock:receive()
        if not line then
            if err == "timeout" then break end
            print("[WARN] Receive error: " .. tostring(err))
            break
        end

        if line:match("HEADER,CLIENT_LIST") then
            in_client_list = true
        elseif in_client_list then
            local parts = {}
            for part in string.gmatch(line, "([^,]+)") do
                table.insert(parts, part)
            end

            if #parts >= 12 then
                table.insert(clients, {
                    name = parts[2],
                    real_address = parts[3],
                    virtual_address = parts[4],
                    bytes_received = parts[5],
                    bytes_sent = parts[6],
                    connected_since = parts[7],
                    cipher = parts[12],
                })
            end
        elseif line:match("ROUTING_TABLE") or line:match("GLOBAL_STATS") then
            break
        end
    end

    print(string.format("[INFO] Found %d clients", #clients))
    return { clients = clients }
end

function vpn.check_events()
    if not vpn.sock then return end

    local line, err = vpn.sock:receive()
    if line then
        if line:match(">CLIENT:ESTABLISHED") then
            print("[EVENT] " .. line)
        end
    elseif err == "closed" then
        print("[WARN] Management closed, reconnecting...")
        vpn.sock = vpn.connect()
    end
end

print("[INFO] Connecting to ubus...")
local conn = ubus.connect()
assert(conn, "Failed to connect to ubus")

-- Create unique ubus object name for this instance
local ubus_object_name = "openvpn." .. INSTANCE_NAME

print(string.format("[INFO] Registering ubus object '%s'...", ubus_object_name))
conn:add({
    [ubus_object_name] = {
        list_clients = {
            function(req, msg)
                print("[UBUS] list_clients called")
                local result = vpn.list_clients()
                conn:reply(req, result)
            end, {}
        },
        kick = {
            function(req, msg)
                print("[UBUS] kick called with name: " .. tostring(msg.name))
                local result = vpn.kick_client(msg.name or "")
                conn:reply(req, result)
            end, { name = ubus.STRING }
        }
    }
})

print("[INFO] Connecting to OpenVPN management interface...")
vpn.sock = vpn.connect()
if not vpn.sock then
    print("[ERROR] Failed to connect to OpenVPN management interface")
    os.exit(1)
end

uloop.init()

local timer
timer = uloop.timer(function()
    vpn.check_events()
    timer:set(CONFIG.check_interval)
end)

timer:set(CONFIG.check_interval)

-- === Start event loop ===
print(string.format("[INFO] server_monitor for '%s' is running", INSTANCE_NAME))
uloop.run()
