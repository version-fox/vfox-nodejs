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

--- Report the Node-API header directory for `vfox include-path nodejs`.
--- Windows release zips ship no headers, and `lib` holds `node_modules`.
--- @param ctx { path: string }
function PLUGIN:Paths(ctx)
    if RUNTIME ~= nil and RUNTIME.osType == "windows" then
        return nil
    end
    local include = ctx.path .. "/include/node"
    local header = io.open(include .. "/node_version.h", "rb")
    if not header then
        return nil
    end
    header:close()
    return { paths = { include = include } }
end
