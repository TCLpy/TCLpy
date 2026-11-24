-- dissector.lua - High-speed Lua packet payload analyzer

-- Initialize protocol state tables
local dissector = {}

function dissector.inspect_payload(payload_str, dport)
    if not payload_str or payload_str == "" then
        return "CLEAN"
    end

    -- Example 1: Fast HTTP Method & URI inspection via Lua patterns
    if dport == 80 or dport == 8080 then
        local method, uri = payload_str:match("^([A-Z]+)%s+([^%s]+)%s+HTTP")
        if method then
            return string.format("HTTP_REQ:%s:%s", method, uri)
        end
    end

    -- Example 2: Detect suspicious magic bytes or shellcode signatures (e.g., x86 NOP sled)
    -- Look for a sequence of \x90 (NOP) bytes
    if payload_str:match("\x90\x90\x90\x90") then
        return "ALERT:NOP_SLED_DETECTED"
    end

    -- Example 3: Scan for SQL injection patterns in raw text strings
    local lower_payload = payload_str:lower()
    if lower_payload:find("union select") or lower_payload:find("or 1=1") then
        return "ALERT:SQL_INJECTION_ATTEMPT"
    end

    return "NORMAL"
end

return dissector
