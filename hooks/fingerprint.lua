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

--- Identify the installed Node.js without running it or inspecting global packages.
--- @param ctx { path: string }
function PLUGIN:Fingerprint(ctx)
    local version = release(ctx.path)
    if version then
        return { facts = { node = version } }
    end

    -- The Windows MSI ships no header. Patch releases can share a file size.
    if RUNTIME.osType == "windows" then
        local exe = io.open(ctx.path .. "/node.exe", "rb")
        if exe then
            local prefix = exe:read(4096)
            local bytes = exe:seek("end")
            exe:close()
            if bytes and bytes > 0 then
                return { facts = { node_exe_bytes = tostring(bytes), node_exe_timestamp = pe_timestamp(prefix) } }
            end
        end
    end
    return nil
end
