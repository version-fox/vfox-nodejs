-- Copyright 2026 Han Li and contributors
--
-- Licensed under the Apache License, Version 2.0 (the "License");
-- you may not use this file except in compliance with the License.
-- You may obtain a copy of the License at
--
--   http://www.apache.org/licenses/LICENSE-2.0
--
-- Unless required by applicable law or agreed to in writing, software
-- distributed under the License is distributed on an "AS IS" BASIS,
-- WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
-- See the License for the specific language governing permissions and
-- limitations under the License.

-- Official tarballs put the three version numbers near the top of this
-- header. Read a bounded prefix: vfox can call this on every use.
local function release(path)
    local header = io.open(path .. "/include/node/node_version.h", "rb")
    if not header then
        return nil
    end
    local text = header:read(8192)
    header:close()
    if not text then
        return nil
    end

    local major = text:match("#define%s+NODE_MAJOR_VERSION%s+(%d+)")
    local minor = text:match("#define%s+NODE_MINOR_VERSION%s+(%d+)")
    local patch = text:match("#define%s+NODE_PATCH_VERSION%s+(%d+)")
    if major and minor and patch then
        return major .. "." .. minor .. "." .. patch
    end
    return nil
end

-- PE offsets are zero-based. Lua 5.1 has no string.unpack.
local function uint32le(data, offset)
    local a, b, c, d = data:byte(offset + 1, offset + 4)
    return a + 256 * (b + 256 * (c + 256 * d))
end

local function pe_timestamp(data)
    if not data or #data < 64 or data:sub(1, 2) ~= "MZ" then
        return nil
    end
    local pe = uint32le(data, 0x3c)
    if pe < 64 or pe + 12 > #data or data:sub(pe + 1, pe + 4) ~= "PE\0\0" then
        return nil
    end
    return tostring(uint32le(data, pe + 8))
end

--- The string value of a top-level property in a JSON object, or nil when the
--- text is not an object, the property is missing or its value is not a string.
--- A "version" inside a dependency or a description does not count. Only this
--- much of JSON is read, so package.json needs no JSON library loaded on every
--- `vfox use`.
local function top_level_string(text, wanted)
    local len = #text

    local function skip_space(pos)
        return text:find("[^ \t\r\n]", pos) or len + 1
    end

    --- Reads the string that starts at pos. Returns the position after its
    --- closing quote and its value, or nil when it is unterminated.
    local function read_string(pos)
        local parts = {}
        local start = pos + 1
        pos = pos + 1
        while pos <= len do
            local char = text:sub(pos, pos)
            if char == '"' then
                parts[#parts + 1] = text:sub(start, pos - 1)
                return pos + 1, table.concat(parts)
            elseif char == "\\" then
                parts[#parts + 1] = text:sub(start, pos - 1)
                local escaped = text:sub(pos + 1, pos + 1)
                local simple = ({
                    ['"'] = '"',
                    ["\\"] = "\\",
                    ["/"] = "/",
                    b = "\b",
                    f = "\f",
                    n = "\n",
                    r = "\r",
                    t = "\t",
                })[escaped]
                if simple then
                    parts[#parts + 1] = simple
                    pos = pos + 2
                else
                    -- \uXXXX: kept as written; no version uses one.
                    parts[#parts + 1] = text:sub(pos, pos + 5)
                    pos = pos + 6
                end
                start = pos
            else
                pos = pos + 1
            end
        end
        return nil
    end

    --- Skips a value that is not a string, up to its comma or closing brace.
    local function skip_value(pos)
        local depth = 0
        local in_string = false
        while pos <= len do
            local char = text:sub(pos, pos)
            if in_string then
                if char == "\\" then
                    pos = pos + 1
                elseif char == '"' then
                    in_string = false
                end
            elseif char == '"' then
                in_string = true
            elseif char == "{" or char == "[" then
                depth = depth + 1
            elseif char == "}" or char == "]" then
                if depth == 0 then
                    return pos
                end
                depth = depth - 1
            elseif char == "," and depth == 0 then
                return pos
            end
            pos = pos + 1
        end
        return nil
    end

    local pos = skip_space(1)
    if text:sub(pos, pos) ~= "{" then
        return nil
    end
    pos = pos + 1
    while pos <= len do
        pos = skip_space(pos)
        if text:sub(pos, pos) ~= '"' then
            return nil
        end
        local key_end, key = read_string(pos)
        if key_end == nil then
            return nil
        end
        pos = skip_space(key_end)
        if text:sub(pos, pos) ~= ":" then
            return nil
        end
        pos = skip_space(pos + 1)
        if text:sub(pos, pos) == '"' then
            local value_end, value = read_string(pos)
            if value_end == nil then
                return nil
            end
            if key == wanted then
                return value
            end
            pos = value_end
        else
            local next_pos = skip_value(pos)
            if next_pos == nil then
                return nil
            end
            pos = next_pos
        end
        pos = skip_space(pos)
        if text:sub(pos, pos) == "," then
            pos = pos + 1
        else
            return nil
        end
    end
    return nil
end

--- The npm that comes with a release names its own version in package.json.
--- Linux and macOS keep it under lib/node_modules; the Windows zip puts
--- node_modules at the root. A missing or unreadable file, or one without a
--- string version, leaves the fact out. vfox compares the facts a receipt
--- recorded, so receipts from before this fact existed do not start to drift.
local function npm_version(path)
    local package = path .. "/lib/node_modules/npm/package.json"
    if RUNTIME.osType == "windows" then
        package = path .. "/node_modules/npm/package.json"
    end
    local file = io.open(package, "rb")
    if not file then
        return nil
    end
    local text = file:read(1024 * 1024)
    file:close()
    if not text then
        return nil
    end
    local version = top_level_string(text, "version")
    if version == nil or version == "" then
        return nil
    end
    return version
end

--- Identify the installed Node.js without running it or inspecting global packages.
--- @param ctx { path: string }
function PLUGIN:Fingerprint(ctx)
    local facts = {}
    local version = release(ctx.path)
    if version then
        facts.node = version
    elseif RUNTIME.osType == "windows" then
        -- The Windows MSI ships no header. Patch releases can share a file size.
        local exe = io.open(ctx.path .. "/node.exe", "rb")
        if exe then
            local prefix = exe:read(4096)
            local bytes = exe:seek("end")
            exe:close()
            if bytes and bytes > 0 then
                facts.node_exe_bytes = tostring(bytes)
                facts.node_exe_timestamp = pe_timestamp(prefix)
            end
        end
    end
    local npm = npm_version(ctx.path)
    if npm then
        facts.npm = npm
    end
    if next(facts) == nil then
        return nil
    end
    return { facts = facts }
end
