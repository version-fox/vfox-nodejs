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

package.path = "./lib/?.lua;" .. package.path
local util = require("util")
-- The plugin keeps what it learned about LTS lines in a file next to itself, which
-- for these tests would be this checkout. They use a file of their own, and every
-- test starts with a fresh one that knows no line, so that an install does not
-- look at the index unless the test says the file is old.
local lts_cache_file = os.tmpname()
os.remove(lts_cache_file)
local real_lts_cache_path = util.lts_cache_path
util.lts_cache_path = function()
    return lts_cache_file
end
--- Write the file of what the plugin learned: `learned` is { [codename] = major }.
local function set_lts_cache(updated, newest, learned)
    local file = assert(io.open(lts_cache_file, "w"))
    file:write("updated " .. updated .. "\n")
    if newest ~= nil then
        file:write("newest " .. newest .. "\n")
    end
    for name, major in pairs(learned or {}) do
        file:write("line " .. name .. " " .. major .. "\n")
    end
    file:close()
end
local state = { failed = 0, passed = 0 }
package.preload.http = function()
    return {
        get = function(args)
            state.requests = state.requests + 1
            if state.responder ~= nil then
                return state.responder(args)
            end
            return state.response, state.request_error
        end,
    }
end
package.preload.json = function()
    return {
        decode = function()
            return state.decoded
        end,
    }
end
PLUGIN = {}
dofile("hooks/available.lua")
dofile("hooks/pre_install.lua")
local function test(name, fn)
    state.response, state.request_error, state.decoded, state.requests, state.responder = nil, nil, nil, 0, nil
    available_result = nil
    os.remove(lts_cache_file .. ".tmp")
    set_lts_cache(os.time(), nil, {})
    local ok, err = pcall(fn)
    if ok then
        state.passed = state.passed + 1
    else
        state.failed = state.failed + 1
        print("FAIL " .. name .. ": " .. tostring(err))
    end
end
local function expect_error(fn, message)
    local ok, err = pcall(fn)
    assert(not ok, "expected error")
    assert(tostring(err):find(message, 1, true), tostring(err))
end
for _, failure in ipairs({ "timeout", "HTTP 503" }) do
    test("search failure and recovery " .. failure, function()
        if failure == "timeout" then
            state.request_error = "timeout"
        else
            state.response = { status_code = 503 }
        end
        expect_error(function()
            PLUGIN:Available({})
        end, failure)
        state.request_error = nil
        state.response = { status_code = 200, body = "index" }
        state.decoded = { { version = "v20.16.0", npm = "10.8.1", lts = "Iron" } }
        assert(PLUGIN:Available({})[1].version == "20.16.0")
        assert(state.requests == 2, "failed response was cached")
    end)
end
-- Since 2026-10-29 nodejs.org lists the pre-release 27.0.0-alpha.0.0.0 at the top
-- of its index. It sorts first, so `latest` used to resolve to it and PreInstall
-- ended in `version not found for provided version 27.0.0-alpha.0.0.0`.
test("pre-releases are not listed and latest is the newest release", function()
    RUNTIME = { osType = "linux", archType = "amd64", envType = "gnu" }
    state.decoded = {
        { version = "v27.0.0-alpha.0.0.0", npm = "11.20.0", lts = false },
        { version = "v26.13.0", npm = "11.20.0", lts = "Lithium" },
        { version = "v26.12.1", npm = "11.20.0", lts = false },
    }
    local filename = "node-v26.13.0-linux-x64.tar.gz"
    local hash = string.rep("e", 64)
    state.responder = function(args)
        if args.url:find("SHASUMS256.txt", 1, true) then
            return { status_code = 200, body = hash .. "  " .. filename .. "\n" }
        end
        return { status_code = 200, body = "index" }
    end
    local versions = {}
    for _, item in ipairs(PLUGIN:Available({})) do
        table.insert(versions, item.version)
    end
    assert(table.concat(versions, " ") == "26.13.0 26.12.1", table.concat(versions, " "))
    local result = PLUGIN:PreInstall({ version = "latest" })
    assert(result.version == "26.13.0", tostring(result.version))
    assert(result.url:sub(-#filename) == filename, result.url)
    assert(result.sha256 == hash, "checksum missing")
end)
local cases = {
    { "windows", "amd64", "win-x64.zip" },
    { "windows", "386", "win-x86.zip" },
    { "windows", "arm64", "win-arm64.zip" },
    { "linux", "amd64", "linux-x64.tar.gz" },
    { "linux", "arm", "linux-armv7l.tar.gz" },
    { "darwin", "arm64", "darwin-arm64.tar.gz" },
}
for _, case in ipairs(cases) do
    test("package " .. case[1] .. "/" .. case[2], function()
        RUNTIME = { osType = case[1], archType = case[2] }
        local filename = "node-v20.16.0-" .. case[3]
        local hash = string.rep("a", 64)
        state.response = { status_code = 200, body = hash .. "  " .. filename .. "\n" }
        local result = PLUGIN:PreInstall({ version = "20.16.0" })
        assert(result.url:sub(-#filename) == filename, result.url)
        assert(result.sha256 == hash, "checksum missing")
        -- vfox downloads with what is in `headers`, or else with Go's User-Agent.
        assert(result.headers ~= nil and result.headers["User-Agent"] ~= nil, "download without a User-Agent")
        assert(not result.headers["User-Agent"]:find("Go-http-client", 1, true), result.headers["User-Agent"])
    end)
end
test("missing architecture", function()
    RUNTIME = { osType = "windows" }
    expect_error(function()
        PLUGIN:PreInstall({ version = "20.16.0" })
    end, "architecture")
    assert(state.requests == 0)
end)
local function with_util(stubs, fn)
    local saved = {}
    for name, value in pairs(stubs) do
        saved[name] = util[name]
        util[name] = value
    end
    local ok, err = pcall(fn)
    for name, value in pairs(saved) do
        util[name] = value
    end
    assert(ok, err)
end
-- musl libc (Alpine, OpenWrt/ImmortalWrt): the plugin must select the
-- *-musl tarball instead of the glibc one.
-- See https://github.com/version-fox/vfox-nodejs/issues/29
test("is_musl honors RUNTIME.envType", function()
    RUNTIME = { osType = "linux", archType = "amd64", envType = "musl" }
    assert(util.is_musl() == true)
    RUNTIME = { osType = "linux", archType = "amd64", envType = "gnu" }
    assert(util.is_musl() == false)
    RUNTIME = { osType = "windows", archType = "amd64" }
    assert(util.is_musl() == false)
end)
-- musl-tools installs this loader even on glibc systems (issue #54).
local function has_musl_loader(path)
    return path == "/lib/ld-musl-x86_64.so.1"
end
test("package linux/amd64 glibc with musl-tools", function()
    RUNTIME = { osType = "linux", archType = "amd64" }
    with_util({
        file_exists = has_musl_loader,
        capture = function(command)
            assert(command == "/usr/bin/getconf GNU_LIBC_VERSION")
            return "glibc 2.41\n", 0
        end,
    }, function()
        local filename = "node-v24.21.0-linux-x64.tar.gz"
        local hash = string.rep("b", 64)
        state.response = { status_code = 200, body = hash .. "  " .. filename .. "\n" }
        local result = PLUGIN:PreInstall({ version = "24.21.0" })
        assert(result.url:sub(-#filename) == filename, result.url)
        assert(result.sha256 == hash, "checksum missing")
    end)
end)
test("is_musl ignores a glibc getconf earlier in PATH on musl", function()
    RUNTIME = { osType = "linux", archType = "amd64" }
    with_util({
        file_exists = has_musl_loader,
        capture = function(command)
            if command == "getconf GNU_LIBC_VERSION" then
                return "glibc 2.44\n", 0
            end
            assert(command == "/usr/bin/getconf GNU_LIBC_VERSION")
            return "getconf: GNU_LIBC_VERSION: unknown variable\n", 1
        end,
    }, function()
        assert(util.is_musl() == true)
    end)
end)
test("is_musl reads the glibc answer after a loader warning", function()
    RUNTIME = { osType = "linux", archType = "amd64" }
    with_util({
        file_exists = has_musl_loader,
        capture = function()
            return "ERROR: ld.so: object from LD_PRELOAD cannot be preloaded: ignored.\nglibc 2.41\n", 0
        end,
    }, function()
        assert(util.is_musl() == false)
    end)
end)
test("is_musl keeps the loader fallback when getconf cannot confirm glibc", function()
    RUNTIME = { osType = "linux", archType = "amd64" }
    for _, probe in ipairs({
        {},
        { "unknown variable", 1 },
        { "glibc 2.41", 1 },
        { "musl", 0 },
        { "warning: glibc 2.41 not found\n", 0 },
    }) do
        with_util({
            file_exists = has_musl_loader,
            capture = function()
                return probe[1], probe[2]
            end,
        }, function()
            assert(util.is_musl() == true)
        end)
    end
end)
test("is_musl skips getconf on Alpine and when no musl loader exists", function()
    RUNTIME = { osType = "linux", archType = "amd64" }
    for _, alpine in ipairs({ true, false }) do
        with_util({
            file_exists = function(path)
                return alpine and (path == "/etc/alpine-release" or has_musl_loader(path))
            end,
            capture = function()
                error("unexpected getconf")
            end,
        }, function()
            assert(util.is_musl() == alpine)
        end)
    end
end)
test("package linux/amd64 musl (official)", function()
    RUNTIME = { osType = "linux", archType = "amd64", envType = "musl" }
    local filename = "node-v22.23.3-linux-x64-musl.tar.gz"
    local hash = string.rep("b", 64)
    state.response = { status_code = 200, body = hash .. "  " .. filename .. "\n" }
    local result = PLUGIN:PreInstall({ version = "22.23.3" })
    assert(result.url:sub(-#filename) == filename, result.url)
    assert(result.sha256 == hash, "checksum missing")
    assert(result.note ~= nil and result.note:find("README.md", 1, true), tostring(result.note))
end)
test("package linux/arm64 musl falls back to unofficial", function()
    RUNTIME = { osType = "linux", archType = "arm64", envType = "musl" }
    local filename = "node-v22.22.0-linux-arm64-musl.tar.gz"
    local official_hash = string.rep("c", 64)
    local unofficial_hash = string.rep("d", 64)
    state.responder = function(args)
        if args.url:find("unofficial-builds.nodejs.org", 1, true) then
            return { status_code = 200, body = unofficial_hash .. "  " .. filename .. "\n" }
        end
        return { status_code = 200, body = official_hash .. "  node-v22.22.0-linux-x64.tar.gz\n" }
    end
    local result = PLUGIN:PreInstall({ version = "22.22.0" })
    assert(result.url:sub(-#filename) == filename, result.url)
    assert(result.url:find("unofficial-builds.nodejs.org", 1, true), result.url)
    assert(result.sha256 == unofficial_hash, "unofficial checksum missing")
    assert(result.headers ~= nil and result.headers["User-Agent"] ~= nil, "unofficial download without a User-Agent")
end)
test("musl unsupported architecture", function()
    RUNTIME = { osType = "linux", archType = "386", envType = "musl" }
    expect_error(function()
        PLUGIN:PreInstall({ version = "22.23.3" })
    end, "musl")
    assert(state.requests == 0)
end)
test("musl on 32-bit ARM names the armv7l package", function()
    RUNTIME = { osType = "linux", archType = "arm", envType = "musl" }
    expect_error(function()
        PLUGIN:PreInstall({ version = "22.23.3" })
    end, "got armv7l")
    assert(state.requests == 0)
end)
-- PostInstall guards the musl libstdc++ runtime Dependency.
dofile("hooks/post_install.lua")
test("post_install skips non-musl systems", function()
    RUNTIME = { osType = "windows", archType = "amd64" }
    PLUGIN:PostInstall({})
    RUNTIME = { osType = "linux", archType = "amd64", envType = "gnu" }
    PLUGIN:PostInstall({})
end)
test("post_install passes when libstdc++ is present", function()
    RUNTIME = { osType = "linux", archType = "amd64", envType = "musl" }
    assert(util.has_libstdcxx() == true, "test host must provide libstdc++")
    PLUGIN:PostInstall({})
end)
test("post_install fails without libstdc++", function()
    RUNTIME = { osType = "linux", archType = "amd64", envType = "musl" }
    local saved = util.file_exists
    util.file_exists = function()
        return false
    end
    expect_error(function()
        PLUGIN:PostInstall({})
    end, "libstdc++")
    util.file_exists = saved
end)
-- PostInstall also runs the unpacked node once: the dynamic loader names any
-- library that is missing, such as libatomic for the musl builds of 26.8.0+.
local musl_node = "/vfox/cache/nodejs/v-26.12.0/nodejs-26.12.0/bin/node"
local loader_error = "Error loading shared library libatomic.so.1: No such file or directory (needed by "
    .. musl_node
    .. ")\nError relocating "
    .. musl_node
    .. ": __atomic_compare_exchange: symbol not found\n"
--- The error PostInstall raises for a node that prints `output` and exits with `status`, nil when it passes.
local function post_install_error(output, status, opts)
    opts = opts or {}
    RUNTIME = { osType = "linux", archType = "amd64", envType = "musl" }
    local install = { sdkInfo = { [opts.sdk or "nodejs"] = { path = "/vfox/cache/nodejs/v-26.12.0/nodejs-26.12.0" } } }
    -- A table field: gopher-lua loses a `local x = nil` that a closure assigns.
    local result = {}
    with_util({
        has_libstdcxx = function()
            return true
        end,
        file_exists = function(path)
            return path == musl_node or (opts.alpine and path == "/etc/alpine-release")
        end,
        capture = function(command)
            state.command = command
            return output, status
        end,
    }, function()
        local ok, err = pcall(function()
            PLUGIN:PostInstall(install)
        end)
        if not ok then
            result.message = tostring(err)
        end
    end)
    return result.message
end
test("post_install names the library the loader cannot find", function()
    local message = post_install_error(loader_error, 127, { alpine = true })
    assert(message ~= nil, "expected an error")
    assert(message:find("the libatomic system package", 1, true), message)
    assert(message:find("`apk add libatomic`", 1, true), message)
    assert(message:find("README.md", 1, true), message)
    assert(state.command == "'" .. musl_node .. "' --version", tostring(state.command))
end)
test("post_install without a known package manager still names the library", function()
    local message = post_install_error(loader_error, 127)
    assert(message ~= nil and message:find("libatomic", 1, true), tostring(message))
    assert(not message:find("apk add", 1, true), message)
end)
test("post_install finds the release under the name of an alias", function()
    local message = post_install_error(loader_error, 127, { sdk = "nodejs-dev" })
    assert(message ~= nil and message:find("libatomic", 1, true), tostring(message))
end)
test("post_install names a library it has no package for", function()
    local message = post_install_error("Error loading shared library libfoo.so.2: No such file or directory\n", 127)
    assert(message ~= nil and message:find("the libfoo.so.2 shared library", 1, true), tostring(message))
end)
test("post_install reports a symbol the libraries lack", function()
    local message = post_install_error("Error relocating /x/bin/node: _ZNSt3foo: symbol not found\n", 127)
    assert(message ~= nil and message:find("cannot run", 1, true), tostring(message))
    assert(message:find("_ZNSt3foo: symbol not found", 1, true), message)
end)
test("post_install passes when node runs", function()
    assert(post_install_error("v26.12.0\n", 0) == nil)
end)
test("post_install leaves the install alone when nothing can be run", function()
    assert(post_install_error(nil, nil) == nil)
end)
test("post_install leaves the install alone when node fails for another reason", function()
    assert(post_install_error("Segmentation fault\n", 139) == nil)
end)
test("post_install does not run node outside musl", function()
    RUNTIME = { osType = "linux", archType = "amd64", envType = "gnu" }
    with_util({
        capture = function()
            error("node must not be run")
        end,
    }, function()
        PLUGIN:PostInstall({ sdkInfo = { nodejs = { path = "/vfox/nodejs" } } })
    end)
end)
test("missing package", function()
    RUNTIME = { osType = "windows", archType = "arm64" }
    state.response = { status_code = 200, body = string.rep("a", 64) .. "  node-v20.16.0-win-x64.zip\n" }
    expect_error(function()
        PLUGIN:PreInstall({ version = "20.16.0" })
    end, "node-v20.16.0-win-arm64.zip")
end)
test("a failed checksum request says why", function()
    RUNTIME = { osType = "linux", archType = "amd64" }
    state.request_error =
        'Get "https://nodejs.org/dist/v20.16.0/SHASUMS256.txt": x509: certificate signed by unknown authority'
    expect_error(function()
        PLUGIN:PreInstall({ version = "20.16.0" })
    end, "get checksum failed: Get")
    state.request_error = nil
    state.response = { status_code = 404 }
    local ok, err = pcall(function()
        PLUGIN:PreInstall({ version = "20.99.0" })
    end)
    assert(not ok, "expected an error")
    assert(tostring(err):find("get checksum failed: HTTP 404 from https://", 1, true), tostring(err))
    assert(tostring(err):find("/v20.99.0/SHASUMS256.txt", 1, true), tostring(err))
end)
-- ParseLegacyFile: the legacy file record drives version selection through
-- resolve_version (codenames) and resolve_legacy_version (strategies).
dofile("hooks/parse_legacy_file.lua")
local function write_legacy(content)
    local path = os.tmpname()
    local file = io.open(path, "wb")
    if file == nil then
        error("cannot write " .. path)
    end
    file:write(content)
    file:close()
    return path
end
-- Installed versions come from vfox as a plain 0-argument callback stored in
-- the context table; a method-style call would pass the table and must fail.
local function installed_versions(...)
    assert(select("#", ...) == 0, "getInstalledVersions must be called as a plain function")
    return { "26.11.1", "22.23.3" }
end
test("legacy exact version in .nvmrc", function()
    local path = write_legacy("22.23.3\n")
    local result = PLUGIN:ParseLegacyFile({
        filepath = path,
        filename = ".nvmrc",
        strategy = "specified",
    })
    os.remove(path)
    assert(result.version == "22.23.3", tostring(result.version))
end)
test("legacy lts codename maps to its major", function()
    local path = write_legacy("lts/jod")
    local result = PLUGIN:ParseLegacyFile({
        filepath = path,
        filename = ".node-version",
        strategy = "specified",
    })
    os.remove(path)
    assert(result.version == "22", tostring(result.version))
end)
test("legacy lts krypton maps to its major", function()
    local path = write_legacy("lts/krypton")
    local result = PLUGIN:ParseLegacyFile({
        filepath = path,
        filename = ".node-version",
        strategy = "specified",
    })
    os.remove(path)
    assert(result.version == "24", tostring(result.version))
end)
-- Node.js 26 entered long-term support on 2026-10-28 as Lithium.
test("legacy lts lithium maps to its major", function()
    local path = write_legacy("lts/lithium")
    local result = PLUGIN:ParseLegacyFile({
        filepath = path,
        filename = ".node-version",
        strategy = "specified",
    })
    os.remove(path)
    assert(result.version == "26", tostring(result.version))
end)
test("legacy lts unknown codename resolves dynamically under latest_available", function()
    state.response = { status_code = 200, body = "index" }
    state.decoded = {
        { version = "v30.0.0", npm = "11.0.0", lts = "Future" },
        { version = "v24.21.0", npm = "11.19.0", lts = "Krypton" },
    }
    local path = write_legacy("lts/future")
    local result = PLUGIN:ParseLegacyFile({
        filepath = path,
        filename = ".nvmrc",
        strategy = "latest_available",
        getInstalledVersions = installed_versions,
    })
    os.remove(path)
    assert(result.version == "30.0.0", tostring(result.version))
end)
test("legacy bare lts resolves to newest LTS dynamically under latest_available", function()
    state.response = { status_code = 200, body = "index" }
    state.decoded = {
        { version = "v22.23.3", npm = "10.9.9", lts = "Jod" },
        { version = "v24.21.0", npm = "11.19.0", lts = "Krypton" },
    }
    local path = write_legacy("lts")
    local result = PLUGIN:ParseLegacyFile({
        filepath = path,
        filename = ".nvmrc",
        strategy = "latest_available",
        getInstalledVersions = installed_versions,
    })
    os.remove(path)
    assert(result.version == "24.21.0", tostring(result.version))
end)
test("legacy lts without match falls back to the query itself", function()
    state.response = { status_code = 200, body = "index" }
    state.decoded = { { version = "v26.11.1", npm = "11.20.0", lts = false } }
    local path = write_legacy("lts/unknown")
    local result = PLUGIN:ParseLegacyFile({
        filepath = path,
        filename = ".nvmrc",
        strategy = "latest_available",
        getInstalledVersions = installed_versions,
    })
    os.remove(path)
    assert(result.version == "lts/unknown", tostring(result.version))
end)
test("legacy latest_installed resolves against installed versions", function()
    local path = write_legacy("22\n")
    local result = PLUGIN:ParseLegacyFile({
        filepath = path,
        filename = ".nvmrc",
        strategy = "latest_installed",
        getInstalledVersions = installed_versions,
    })
    os.remove(path)
    assert(result.version == "22.23.3", tostring(result.version))
end)
test("legacy latest_available resolves against the index", function()
    state.response = { status_code = 200, body = "index" }
    state.decoded = { { version = "v26.11.1" }, { version = "v22.23.3" } }
    local path = write_legacy("22\n")
    local result = PLUGIN:ParseLegacyFile({
        filepath = path,
        filename = ".nvmrc",
        strategy = "latest_available",
        getInstalledVersions = installed_versions,
    })
    os.remove(path)
    assert(result.version == "22.23.3", tostring(result.version))
end)
-- Version files name a release by its numbers, not by its text.
local function installed_list(list)
    return function(...)
        assert(select("#", ...) == 0, "getInstalledVersions must be called as a plain function")
        return list
    end
end
local function legacy_version(content, strategy, installed)
    local path = write_legacy(content)
    local ok, result = pcall(function()
        return PLUGIN:ParseLegacyFile({
            filepath = path,
            filename = ".nvmrc",
            strategy = strategy,
            getInstalledVersions = installed_list(installed or {}),
        })
    end)
    os.remove(path)
    assert(ok, result)
    return result.version
end
test("legacy latest_installed takes the newest release by number", function()
    -- vfox lists installed releases as text, descending: 22.9.0 comes before 22.23.3.
    local installed = { "26.12.0", "22.9.0", "22.3.0", "22.23.3", "20.20.2" }
    assert(legacy_version("22", "latest_installed", installed) == "22.23.3")
    assert(legacy_version("22.3", "latest_installed", installed) == "22.3.0")
    assert(legacy_version("lts/jod", "latest_installed", installed) == "22.23.3")
    assert(state.requests == 0, "installed releases answer without the index")
end)
test("legacy prefixes are matched by numbers, part by part", function()
    state.response = { status_code = 200, body = "index" }
    state.decoded = { { version = "v22.23.3" }, { version = "v22.2.1" } }
    -- 22.2 is not the start of 22.23.3. Nothing installed matches, so the index answers.
    assert(legacy_version("22.2", "latest_installed", { "22.23.3" }) == "22.2.1")
    assert(legacy_version("22.2", "latest_installed", { "22.23.3", "22.2.1" }) == "22.2.1")
    assert(legacy_version("22.23", "latest_installed", { "22.23.3", "22.2.1" }) == "22.23.3")
end)
test("legacy wildcards stand for the rest of a release number", function()
    local installed = { "22.9.0", "22.23.3" }
    for _, text in ipairs({ "22.x", "22.X", "22.x.x", "22.*", "v22.x" }) do
        assert(legacy_version(text, "latest_installed", installed) == "22.23.3", text)
    end
end)
test("legacy text that is not a release number is left alone", function()
    local texts = { "node", "stable", "iron", "lts/-1", "lts/(", ">=20", "^22.0.0", "~22.23", "22.x.1", "22..3", "x" }
    for _, text in ipairs(texts) do
        assert(legacy_version(text, "latest_installed", { "22.23.3" }) == text, text)
    end
    assert(legacy_version("node", "latest_available") == "node")
    assert(state.requests == 0, "text that is no release number needs no index")
end)
test("legacy only drops a leading v", function()
    assert(legacy_version("V22.23.3", "specified") == "22.23.3")
    assert(legacy_version("v22", "latest_installed", { "22.23.3" }) == "22.23.3")
    -- A codename with a v inside keeps it.
    state.response = { status_code = 200, body = "index" }
    state.decoded = {
        { version = "v30.1.0", npm = "11.0.0", lts = "Vanadium" },
        { version = "v30.0.0", npm = "11.0.0", lts = "Vanadium" },
    }
    assert(legacy_version("lts/vanadium", "latest_available") == "30.1.0")
end)
test("legacy latest_available takes the newest matching release", function()
    state.response = { status_code = 200, body = "index" }
    state.decoded = {
        { version = "v22.9.0" },
        { version = "v22.23.3" },
        { version = "v22.3.0" },
        { version = "v20.20.2" },
    }
    assert(legacy_version("22", "latest_available") == "22.23.3")
    assert(legacy_version("22.3", "latest_available") == "22.3.0")
    assert(legacy_version("22.x", "latest_available") == "22.23.3")
    assert(legacy_version("18", "latest_available") == "18")
end)
test("legacy latest_available exact releases need no index", function()
    state.request_error = "offline"
    assert(legacy_version("v22.23.3", "latest_available", { "24.21.0" }) == "22.23.3")
    assert(state.requests == 0, "an exact release should not fetch the index")
end)
test("legacy latest_installed exact releases need no index without an installed match", function()
    state.request_error = "offline"
    assert(legacy_version("18.20.8", "latest_installed", { "24.21.0" }) == "18.20.8")
    assert(state.requests == 0, "an exact release should not fetch the index")
end)
test("legacy latest_available falls back to matching installed releases when offline", function()
    state.request_error = "offline"
    local installed = { "24.21.0", "22.9.0", "22.23.3" }
    assert(legacy_version("22.x", "latest_available", installed) == "22.23.3")
    assert(legacy_version("lts/jod", "latest_available", installed) == "22.23.3")
    assert(legacy_version("20", "latest_available", installed) == "20")
end)
-- `lts` and `lts/*` are the highest line of the codename table, offline.
test("legacy bare lts is the newest line of the table", function()
    for _, text in ipairs({ "lts", "lts/*", "LTS/*" }) do
        assert(legacy_version(text, "specified") == "26", text)
        assert(legacy_version(text, "latest_installed", { "26.12.0", "24.21.0" }) == "26.12.0", text)
    end
    assert(state.requests == 0, "the table answers without the index")
end)
-- Windows PowerShell 5.1 writes UTF-16 with a byte order mark for `>`, `>>` and
-- `Out-File`, and UTF-8 with one for `-Encoding UTF8`.
local function utf16(text, little_endian)
    local bytes = { little_endian and "\255\254" or "\254\255" }
    for i = 1, #text do
        local char = text:sub(i, i)
        table.insert(bytes, little_endian and (char .. "\0") or ("\0" .. char))
    end
    return table.concat(bytes)
end
test("legacy files in UTF-16 or with a byte order mark are read", function()
    local installed = { "22.23.3" }
    for _, text in ipairs({ "22.23.3\r\n", "v22.23.3", "22.23.3" }) do
        local encoded = {
            ["UTF-8 with a mark"] = "\239\187\191" .. text,
            ["UTF-16 little endian"] = utf16(text, true),
            ["UTF-16 big endian"] = utf16(text, false),
        }
        for name, content in pairs(encoded) do
            assert(legacy_version(content, "specified") == "22.23.3", name .. ": " .. text)
        end
    end
    assert(legacy_version(utf16("lts/jod\r\n", true), "latest_installed", installed) == "22.23.3")
    assert(legacy_version(utf16("22\r\n", false), "latest_installed", installed) == "22.23.3")
    assert(legacy_version("\239\187\191", "specified") == nil, "a mark alone is an empty file")
end)
test("decode_text returns text without a mark as it is", function()
    for _, text in ipairs({ "", "22.23.3\n", "lts/*", "\255", "\254", "\239\187", "x\255\254y" }) do
        assert(util.decode_text(text) == text, text)
    end
end)
test("decode_text reads UTF-16 as UTF-8", function()
    assert(util.decode_text(utf16("22.23.3\r\n", true)) == "22.23.3\r\n")
    assert(util.decode_text(utf16("22.23.3\r\n", false)) == "22.23.3\r\n")
    -- U+00E9, U+4E2D and U+1F600 (a surrogate pair), little endian.
    assert(util.decode_text("\255\254\233\0\45\78\61\216\0\222") == "\195\169\228\184\173\240\159\152\128")
    -- Big endian.
    assert(util.decode_text("\254\255\0\233\78\45\216\61\222\0") == "\195\169\228\184\173\240\159\152\128")
end)
test("decode_text replaces what UTF-16 cannot say and ignores a half unit", function()
    local replacement = "\239\191\189"
    -- A lone high surrogate, a lone low surrogate, and a high one at the end.
    assert(util.decode_text("\255\254\61\216a\0") == replacement .. "a")
    assert(util.decode_text("\255\254\0\222a\0") == replacement .. "a")
    assert(util.decode_text("\255\254a\0\61\216") == "a" .. replacement)
    -- One byte too many.
    assert(util.decode_text("\255\2542\0" .. "9") == "2")
    assert(util.decode_text("\255\254") == "")
    assert(util.decode_text("\255\254" .. "9") == "")
end)
-- LTS lines. The index names them; the plugin keeps what it learned in a file next
-- to itself (UTIL.remember_lts), and ParseLegacyFile reads that file, because it
-- runs at every prompt and must not fetch the index. The built-in table is the
-- fallback for a plugin that has not learned any yet.
test("lts_summary reads the named lines and the newest LTS line of an index", function()
    local summary = util.lts_summary({
        { version = "v27.0.0-alpha.0.0.0", lts = false },
        { version = "v28.1.0", lts = "Mercury" },
        { version = "v28.0.0", lts = "Mercury" },
        { version = "v27.2.0", lts = true },
        { version = "v26.13.0", lts = "Lithium" },
        { version = "v26.12.1", lts = false },
        { version = "v24.22.2", lts = "Krypton" },
        { version = "22.1.0", lts = "Jod" },
        { version = "v20.1.0", lts = "not a name" },
        { lts = "Nameless" },
        "not a release",
    })
    assert(summary.newest == 28, tostring(summary.newest))
    assert(summary.lines.mercury == 28 and summary.lines.lithium == 26 and summary.lines.krypton == 24)
    assert(summary.lines.jod == 22, "a version without the leading v counts")
    local count = 0
    for _ in pairs(summary.lines) do
        count = count + 1
    end
    assert(count == 4, "only named lines: " .. count)
    local nothing = util.lts_summary("not an index")
    assert(nothing.newest == nil and next(nothing.lines) == nil)
    -- A line without a name counts for the newest only.
    local unnamed = util.lts_summary({ { version = "v27.2.0", lts = true } })
    assert(unnamed.newest == 27 and next(unnamed.lines) == nil)
end)
test("the plugin directory is where lib/util.lua is found in package.path", function()
    -- The tests run from the checkout, with ./lib/?.lua first.
    local dir, separator = util.plugin_dir()
    assert(dir == "." and separator == "/", tostring(dir))
    local saved = package.path
    local ok, err = pcall(function()
        package.path = "/home/me/.vfox/plugin/nodejs/hooks/?.lua;/home/me/.vfox/plugin/nodejs/lib/?.lua"
        with_util({
            file_exists = function(path)
                return path == "/home/me/.vfox/plugin/nodejs/lib/util.lua"
            end,
        }, function()
            local found, sep = util.plugin_dir()
            assert(found == "/home/me/.vfox/plugin/nodejs" and sep == "/", tostring(found))
        end)
        package.path =
            "C:\\Users\\me\\.vfox\\plugin\\nodejs\\hooks\\?.lua;C:\\Users\\me\\.vfox\\plugin\\nodejs\\lib\\?.lua"
        with_util({
            file_exists = function()
                return true
            end,
            plugin_dir = util.plugin_dir,
            lts_cache_path = real_lts_cache_path,
        }, function()
            local found, sep = util.plugin_dir()
            assert(found == "C:\\Users\\me\\.vfox\\plugin\\nodejs" and sep == "\\", tostring(found))
            assert(util.lts_cache_path() == "C:\\Users\\me\\.vfox\\plugin\\nodejs\\.lts-cache", util.lts_cache_path())
        end)
        -- Nothing in package.path tells: no directory, so no file.
        package.path = "./somewhere/?.lua"
        with_util({ lts_cache_path = real_lts_cache_path }, function()
            assert(util.plugin_dir() == nil and util.lts_cache_path() == nil)
        end)
    end)
    package.path = saved
    assert(ok, err)
end)
test("what the plugin learned is written whole and read back", function()
    os.remove(lts_cache_file)
    assert(util.read_lts_cache() == nil, "no file, nothing learned")
    local index = { { version = "v28.0.0", lts = "Mercury" }, { version = "v26.13.0", lts = "Lithium" } }
    assert(util.write_lts_cache(util.lts_summary(index)) == true)
    local learned = assert(util.read_lts_cache())
    assert(learned.newest == 28 and learned.lines.mercury == 28 and learned.lines.lithium == 26)
    assert(math.abs(os.time() - learned.updated) < 10, "the time is kept")
    assert(io.open(lts_cache_file .. ".tmp", "r") == nil, "the temporary file stays behind")
    -- An index without LTS lines is not written over what is there.
    assert(util.write_lts_cache({ lines = {} }) == false)
    assert(util.read_lts_cache().lines.mercury == 28)
end)
test("a damaged file, a directory that cannot be written and an unknown directory do no harm", function()
    local file = assert(io.open(lts_cache_file, "w"))
    file:write("garbage\nline x\nline mercury twenty-eight\nnewest many\n" .. string.rep("z", 70000))
    file:close()
    local learned = assert(util.read_lts_cache())
    assert(next(learned.lines) == nil and learned.newest == nil and learned.updated == 0, "a file that big is not read")
    file = assert(io.open(lts_cache_file, "w"))
    file:write(
        "line mercury 28\nline bad name 3\nline x\nline n!trogen 7\nline neon 1.5\nnewest 28\nupdated 7\nnewest many\n"
    )
    file:close()
    learned = assert(util.read_lts_cache())
    assert(learned.lines.mercury == 28 and learned.newest == 28 and learned.updated == 7)
    assert(
        learned.lines.bad == nil and learned.lines["n!trogen"] == nil and learned.lines.neon == nil,
        "only a name and a whole major"
    )
    with_util({
        lts_cache_path = function()
            return "/no-such-directory-for-vfox-nodejs/.lts-cache"
        end,
    }, function()
        assert(util.write_lts_cache({ lines = { mercury = 28 }, newest = 28 }) == false)
        assert(util.read_lts_cache() == nil)
        util.remember_lts({ { version = "v28.0.0", lts = "Mercury" } })
    end)
    with_util({
        lts_cache_path = function()
            return nil
        end,
    }, function()
        assert(util.write_lts_cache({ lines = { mercury = 28 }, newest = 28 }) == false)
        assert(util.read_lts_cache() == nil)
        local lines, newest = util.known_lts_lines()
        assert(lines.lithium == 26 and newest == 26, "the built-in table answers")
    end)
end)
test("Available remembers the LTS lines of the index", function()
    os.remove(lts_cache_file)
    state.response = { status_code = 200, body = "index" }
    state.decoded = {
        { version = "v28.0.0", npm = "12.0.0", lts = "Mercury" },
        { version = "v27.0.0-alpha.0.0.0", npm = "11.20.0", lts = false },
        { version = "v26.13.0", npm = "11.20.0", lts = "Lithium" },
    }
    assert(PLUGIN:Available({})[1].version == "28.0.0")
    local learned = assert(util.read_lts_cache())
    assert(learned.lines.mercury == 28 and learned.lines.lithium == 26 and learned.newest == 28)
    -- Where nothing can be written, Available still answers.
    available_result = nil
    with_util({
        lts_cache_path = function()
            return "/no-such-directory-for-vfox-nodejs/.lts-cache"
        end,
    }, function()
        assert(PLUGIN:Available({})[1].version == "28.0.0")
    end)
end)
test("a line that the plugin learned works without the index, before the built-in table", function()
    local installed = { "28.1.0", "26.11.1" }
    set_lts_cache(os.time(), 28, { mercury = 28 })
    assert(legacy_version("lts/mercury", "latest_installed", installed) == "28.1.0")
    assert(legacy_version("lts-Mercury", "latest_installed", installed) == "28.1.0")
    assert(legacy_version("lts/*", "latest_installed", installed) == "28.1.0")
    assert(legacy_version("lts", "latest_installed", installed) == "28.1.0")
    assert(legacy_version("lts/lithium", "latest_installed", installed) == "26.11.1", "the table still answers")
    assert(legacy_version("lts/mercury", "specified") == "28")
    assert(
        legacy_version("lts/nitrogen", "latest_installed", installed) == "lts/nitrogen",
        "an unknown line is left alone"
    )
    assert(state.requests == 0, "what was learned answers without the index")
    -- Before the plugin has learned it, the line is unknown, and lts/* is the newest in the table.
    os.remove(lts_cache_file)
    assert(legacy_version("lts/mercury", "latest_installed", installed) == "lts/mercury")
    assert(legacy_version("lts/*", "latest_installed", installed) == "26.11.1")
    -- What was learned wins over the table for a line in both. The newest of the two is the newest line.
    set_lts_cache(os.time(), 24, { iron = 21 })
    assert(legacy_version("lts/iron", "latest_installed", { "21.1.0", "20.9.0" }) == "21.1.0")
    assert(legacy_version("lts/*", "latest_installed", installed) == "26.11.1", "an older cache does not lower it")
    assert(state.requests == 0)
end)
local function lts_install_fixture()
    RUNTIME = { osType = "linux", archType = "amd64", envType = "gnu" }
    local filename = "node-v20.16.0-linux-x64.tar.gz"
    local hash = string.rep("a", 64)
    local fixture = { index_requests = 0, hash = hash, index_status = 200 }
    state.decoded = {
        { version = "v28.0.0", npm = "12.0.0", lts = "Mercury" },
        { version = "v20.16.0", npm = "10.8.1", lts = "Iron" },
    }
    state.responder = function(args)
        if args.url:find("SHASUMS256.txt", 1, true) then
            return { status_code = fixture.sums_status or 200, body = hash .. "  " .. filename .. "\n" }
        end
        fixture.index_requests = fixture.index_requests + 1
        return { status_code = fixture.index_status, body = "index" }
    end
    return fixture
end
test("an install learns the LTS lines when the file is missing or a day old, and not otherwise", function()
    local fixture = lts_install_fixture()
    os.remove(lts_cache_file)
    local result = PLUGIN:PreInstall({ version = "20.16.0" })
    assert(result.sha256 == fixture.hash)
    assert(fixture.index_requests == 1, "no file: the index is fetched, " .. fixture.index_requests)
    assert(util.read_lts_cache().lines.mercury == 28, "and kept")
    available_result = nil
    PLUGIN:PreInstall({ version = "20.16.0" })
    assert(fixture.index_requests == 1, "a fresh file is enough, " .. fixture.index_requests)
    available_result = nil
    set_lts_cache(os.time() - 2 * 24 * 60 * 60, 26, {})
    PLUGIN:PreInstall({ version = "20.16.0" })
    assert(fixture.index_requests == 2, "a file from two days ago is refreshed, " .. fixture.index_requests)
    -- A time in the future is not fresh either.
    available_result = nil
    set_lts_cache(os.time() + 5 * 24 * 60 * 60, 26, {})
    PLUGIN:PreInstall({ version = "20.16.0" })
    assert(fixture.index_requests == 3, "a file from the future is refreshed, " .. fixture.index_requests)
end)
test("an install does not depend on learning, and does not fetch the index for nothing", function()
    local fixture = lts_install_fixture()
    os.remove(lts_cache_file)
    fixture.index_status = 503
    assert(PLUGIN:PreInstall({ version = "20.16.0" }).sha256 == fixture.hash, "a failing index changes nothing")
    assert(fixture.index_requests == 1)
    fixture.index_requests = 0
    fixture.index_status = 200
    available_result = nil
    with_util({
        lts_cache_path = function()
            return "/no-such-directory-for-vfox-nodejs/.lts-cache"
        end,
    }, function()
        assert(PLUGIN:PreInstall({ version = "20.16.0" }).sha256 == fixture.hash)
        assert(fixture.index_requests == 0, "nowhere to keep it, so no index: " .. fixture.index_requests)
    end)
    -- An install that fails before it has a checksum has not got as far as learning.
    os.remove(lts_cache_file)
    fixture.sums_status = 404
    expect_error(function()
        PLUGIN:PreInstall({ version = "20.16.0" })
    end, "HTTP 404")
    assert(fixture.index_requests == 0, "a failed install fetches no index")
end)
-- PreUse notes a `node` that vfox keeps ahead of its own paths, such as the
-- one `pnpm runtime set node -g` writes to $PNPM_HOME/bin.
dofile("hooks/pre_use.lua")
local function with_path(path, existing, fn)
    local saved_getenv, saved_exists, saved_print = os.getenv, util.file_exists, print
    local printed = {}
    os.getenv = function(key)
        if key == "PATH" then
            return path
        end
        return saved_getenv(key)
    end
    util.file_exists = function(p)
        return existing[p] == true
    end
    print = function(line)
        table.insert(printed, line)
    end
    local ok, err = pcall(fn)
    os.getenv, util.file_exists, print = saved_getenv, saved_exists, saved_print
    assert(ok, err)
    return printed
end
local installed = { ["24.21.0"] = { version = "24.21.0" }, ["22.23.3"] = { version = "22.23.3" } }
test("pre_use notes a node ahead of vfox on old vfox", function()
    RUNTIME = { osType = "linux", archType = "amd64", version = "1.0.13" }
    local printed = with_path("/home/u/.local/share/pnpm/bin:/home/u/.vfox/sdks/nodejs/bin:/usr/bin", {
        ["/home/u/.local/share/pnpm/bin/node"] = true,
        ["/home/u/.vfox/sdks/nodejs/bin/node"] = true,
    }, function()
        assert(PLUGIN:PreUse({ version = "24", installedSdks = installed }).version == "24.21.0")
    end)
    assert(#printed == 1, "expected one note")
    assert(printed[1]:find("/home/u/.local/share/pnpm/bin/node", 1, true), printed[1])
    assert(printed[1]:find("nodejs@24.21.0", 1, true), printed[1])
    assert(printed[1]:find("docs/pnpm.md", 1, true), printed[1])
end)
test("pre_use notes without RUNTIME.version (old vfox)", function()
    RUNTIME = { osType = "linux", archType = "amd64" }
    local printed = with_path("/home/u/.local/share/pnpm/bin:/home/u/.vfox/sdks/nodejs/bin:/usr/bin", {
        ["/home/u/.local/share/pnpm/bin/node"] = true,
        ["/home/u/.vfox/sdks/nodejs/bin/node"] = true,
    }, function()
        assert(PLUGIN:PreUse({ version = "24", installedSdks = installed }).version == "24.21.0")
    end)
    assert(#printed == 1, "expected one note without RUNTIME.version")
end)
test("pre_use stays quiet with a shadowing node on vfox 1.1.0+", function()
    -- vfox 1.1.0 warns itself and appends PLUGIN.shadowHints; the plugin's
    -- own Note would duplicate it. See https://github.com/version-fox/vfox/issues/737
    for _, version in ipairs({ "1.1.0", "v1.1.0", "1.2.0", "2.0.0" }) do
        RUNTIME = { osType = "linux", archType = "amd64", version = version }
        local printed = with_path("/home/u/.local/share/pnpm/bin:/home/u/.vfox/sdks/nodejs/bin:/usr/bin", {
            ["/home/u/.local/share/pnpm/bin/node"] = true,
            ["/home/u/.vfox/sdks/nodejs/bin/node"] = true,
        }, function()
            assert(PLUGIN:PreUse({ version = "24", installedSdks = installed }).version == "24.21.0")
        end)
        assert(#printed == 0, version .. " should stay quiet, got " .. tostring(printed[1]))
    end
end)
test("pre_use stays quiet when vfox comes first", function()
    RUNTIME = { osType = "linux", archType = "amd64" }
    local printed = with_path("/home/u/.vfox/sdks/nodejs/bin:/home/u/.local/share/pnpm/bin", {
        ["/home/u/.local/share/pnpm/bin/node"] = true,
    }, function()
        assert(PLUGIN:PreUse({ version = "22.23.3", installedSdks = installed }).version == "22.23.3")
    end)
    assert(#printed == 0, tostring(printed[1]))
end)
test("pre_use keeps an exact installed name that is also a prefix of another release", function()
    RUNTIME = { osType = "linux", archType = "amd64", version = "1.1.1" }
    local with_major_link = {
        ["22.23.3"] = { version = "22.23.3" },
        ["22"] = { version = "22" },
    }
    assert(PLUGIN:PreUse({ version = "22", installedSdks = with_major_link }).version == "22")
    assert(PLUGIN:PreUse({ version = "22.23", installedSdks = with_major_link }).version == "22.23.3")

    local with_minor_link = {
        ["22.23.3"] = { version = "22.23.3" },
        ["22.23"] = { version = "22.23" },
    }
    assert(PLUGIN:PreUse({ version = "22.23", installedSdks = with_minor_link }).version == "22.23")
end)
test("shadowing_node follows vfox's PATH split", function()
    RUNTIME = { osType = "linux", archType = "amd64" }
    local existing = { ["/opt/node/bin/node"] = true }
    with_path("/opt/node/bin/:/home/u/.version-fox/temp/1/nodejs/bin", existing, function()
        assert(util.shadowing_node() == "/opt/node/bin/node", tostring(util.shadowing_node()))
    end)
    -- Behind another SDK's vfox path the entry ranks below every vfox path.
    with_path("/home/u/.vfox/sdks/java/bin:/opt/node/bin:/home/u/.vfox/sdks/nodejs/bin", existing, function()
        assert(util.shadowing_node() == nil)
    end)
    -- No vfox path yet: vfox will put its paths first.
    with_path("/opt/node/bin:/usr/bin", existing, function()
        assert(util.shadowing_node() == nil)
    end)
end)
test("shadowing_node on windows", function()
    RUNTIME = { osType = "windows", archType = "amd64" }
    local pnpm = "C:\\Users\\u\\AppData\\Local\\pnpm\\bin"
    with_path(pnpm .. ";C:\\Users\\u\\.vfox\\sdks\\nodejs;C:\\Windows", {
        [pnpm .. "\\node.exe"] = true,
    }, function()
        assert(util.shadowing_node() == pnpm .. "\\node.exe", tostring(util.shadowing_node()))
    end)
end)
test("supports_shadow_hints follows RUNTIME.version", function()
    -- vfox 1.1.0 added PLUGIN.shadowHints. See https://github.com/version-fox/vfox/issues/737
    local old = { "0.6.0", "1.0.0", "1.0.13", "1.0.99", "0.99.99", "1.0.0", "" }
    for _, version in ipairs(old) do
        RUNTIME = { osType = "linux", archType = "amd64", version = version }
        assert(util.supports_shadow_hints() == false, version .. " should be old")
    end
    RUNTIME = nil
    assert(util.supports_shadow_hints() == false, "nil RUNTIME should be old")
    RUNTIME = { osType = "linux", archType = "amd64" }
    assert(util.supports_shadow_hints() == false, "missing version should be old")
    local new = { "1.1.0", "v1.1.0", "1.1.1", "1.2.0", "2.0.0", "1.10.0" }
    for _, version in ipairs(new) do
        RUNTIME = { osType = "linux", archType = "amd64", version = version }
        assert(util.supports_shadow_hints() == true, version .. " should be new")
    end
end)
test("metadata declares shadowHints for known managers", function()
    local saved_plugin = PLUGIN
    PLUGIN = {}
    dofile("metadata.lua")
    local hints = PLUGIN.shadowHints
    PLUGIN = saved_plugin
    assert(hints ~= nil, "missing shadowHints")
    local want = {
        pnpm = { command = "pnpm remove %-g node", url = "docs/pnpm%.md" },
        mise = { command = "mise unuse %-g node", url = "docs/managers%.md#mise" },
        asdf = { command = "asdf uninstall nodejs", url = "docs/managers%.md#asdf" },
        nvm = { command = "nvm deactivate", url = "docs/managers%.md#nvm" },
        ["\\scoop\\apps\\nodejs"] = { command = "scoop uninstall", url = "docs/managers%.md#scoop" },
        ["homebrew/bin/"] = { command = "brew unlink node", url = "docs/managers%.md#homebrew" },
        ["/opt/node@"] = { command = "PATH", url = "docs/managers%.md#homebrew" },
        ["\\program files\\nodejs\\"] = { command = "winget uninstall", url = "docs/managers%.md#winget" },
    }
    local seen = {}
    for _, hint in ipairs(hints) do
        assert(type(hint.match) == "string" and hint.match ~= "", "match must not be empty")
        assert(type(hint.message) == "string" and hint.message ~= "", "message must not be empty")
        local key = hint.match:lower()
        local expected = want[key]
        assert(expected ~= nil, "unexpected shadowHints match: " .. tostring(hint.match))
        assert(not seen[key], "duplicate shadowHints match: " .. key)
        seen[key] = true
        assert(hint.message:find(expected.command, 1) ~= nil, hint.message)
        assert(hint.url ~= nil and hint.url:find(expected.url, 1) ~= nil, tostring(hint.url))
    end
    for key in pairs(want) do
        assert(seen[key], "shadowHints must match " .. key)
    end
end)
test("only the matching manager suggests how to stop shadowing node", function()
    local saved_plugin = PLUGIN
    dofile("metadata.lua")
    local hints = PLUGIN.shadowHints
    PLUGIN = saved_plugin

    -- vfox prints every case-insensitive substring match.
    local function check(path, command)
        local message
        for _, hint in ipairs(hints) do
            if path:lower():find(hint.match:lower(), 1, true) then
                assert(not message, "multiple hints for " .. path)
                message = hint.message
            end
        end
        if command then
            assert(message and message:find(command, 1, true), "wrong hint for " .. path)
        else
            assert(not message, "unexpected hint for " .. path)
        end
    end

    check("/usr/local/nodejs/bin/node")
    check("/home/u/.nvm/versions/node/v22.14.0/bin/node", "nvm deactivate")
    check([[C:\nvm4w\nodejs\node.exe]], "nvm off")
    check([[C:\Users\u\scoop\apps\nodejs\current\node.exe]], "scoop list nodejs")
    check([[C:\Users\u\scoop\apps\nodejs-lts\current\node.exe]], "scoop list nodejs")
    check([[C:\Users\u\scoop\apps\nodejs22\current\node.exe]], "scoop list nodejs")
    check([[C:\Users\u\scoop\persist\pnpm\bin\node.exe]], "pnpm remove")
    check([[C:\Users\u\scoop\persist\fnm\node-versions\v22.14.0\installation\node.exe]])
    check([[C:\Users\u\scoop\persist\nvm1\nodejs\nodejs\node.exe]], "nvm off")
    check([[C:\Program Files\nodejs\node.exe]], "OpenJS.NodeJS.LTS")
    check([[C:\Program Files\nodejs\node.exe]], "nvm off")
    check("/opt/homebrew/bin/node", "brew unlink node")
    check("/opt/homebrew/opt/node@22/bin/node", "opt/node@")
    check("/usr/local/opt/node@24/bin/node", "opt/node@")
end)
-- A link can keep its directory while the release inside it changes. Use
-- temporary files so the tests exercise read and seek on vfox's interpreter.
dofile("hooks/fingerprint.lua")
local function fingerprint(os_type, files)
    RUNTIME = { osType = os_type, archType = "arm64" }
    local open = io.open
    io.open = function(path, mode)
        assert(mode == "rb")
        local data = files[path]
        if data == nil then
            return nil
        end
        local f = assert(io.tmpfile())
        f:write(data)
        f:seek("set")
        return f
    end
    local ok, result = pcall(PLUGIN.Fingerprint, PLUGIN, { path = "Node SDK", version = "22.24.0" })
    io.open = open
    assert(ok, result)
    assert(state.requests == 0)
    return result
end
test("fingerprint reads the installed release rather than the link name", function()
    local path = "Node SDK/include/node/node_version.h"
    local header = "/*"
        .. string.rep(" ", 1536)
        .. "*/\r\n"
        .. "#define NODE_MAJOR_VERSION 22\r\n#define NODE_MINOR_VERSION 24\r\n#define NODE_PATCH_VERSION 0\r\n"
    local files = { [path] = header }
    assert(fingerprint("linux", files).facts.node == "22.24.0")
    files[path] = header:gsub("VERSION 22", "VERSION 24")
    assert(fingerprint("darwin", files).facts.node == "24.24.0")
end)
test("fingerprint distinguishes Windows patch releases of the same size", function()
    -- The x64 builds of 20.13.0 and 20.13.1 have a PE header at byte 312.
    local dos = "MZ" .. string.rep("\0", 58) .. string.char(56, 1, 0, 0)
    local pe = dos .. string.rep("\0", 312 - #dos) .. "PE\0\0" .. string.char(100, 134, 7, 0)
    local path = "Node SDK/node.exe"
    local first = fingerprint("windows", { [path] = pe .. string.char(24, 12, 58, 102) }).facts
    local next_patch = fingerprint("windows", { [path] = pe .. string.char(44, 153, 60, 102) }).facts
    assert(first.node_exe_bytes == "324" and next_patch.node_exe_bytes == first.node_exe_bytes)
    assert(first.node_exe_timestamp == "1715080216")
    assert(next_patch.node_exe_timestamp == "1715247404")
end)
test("fingerprint keeps the size alone for incomplete or invalid PE headers", function()
    local dos = "MZ" .. string.rep("\0", 58)
    local pe = string.char(64, 0, 0, 0) .. "PE\0\0" .. string.rep("\0", 8)
    for _, data in ipairs({
        "MZ",
        dos .. pe:sub(1, -2),
        dos .. string.char(255, 255, 255, 255),
        dos .. pe:gsub("PE", "NE"),
        string.rep("\0", 60) .. pe,
    }) do
        local facts = fingerprint("windows", { ["Node SDK/node.exe"] = data }).facts
        assert(facts.node_exe_bytes == tostring(#data))
        assert(facts.node_exe_timestamp == nil)
    end
end)
test("fingerprint notices changes in size without a Windows header", function()
    local files = { ["Node SDK/node.exe"] = "MZ\0\r\n" }
    assert(fingerprint("windows", files).facts.node_exe_bytes == "5")
    files["Node SDK/node.exe"] = "MZ\0\r\n\0"
    assert(fingerprint("windows", files).facts.node_exe_bytes == "6")
end)
test("fingerprint prefers the release to the binary size when both are available", function()
    local files = {
        ["Node SDK/include/node/node_version.h"] = [[
#define NODE_MAJOR_VERSION 24
#define NODE_MINOR_VERSION 3
#define NODE_PATCH_VERSION 1
]],
        ["Node SDK/node.exe"] = "MZ",
    }
    local facts = fingerprint("windows", files).facts
    assert(facts.node == "24.3.1")
    assert(facts.node_exe_bytes == nil)
    assert(facts.node_exe_timestamp == nil)
end)
test("fingerprint returns no facts without an identifiable installation", function()
    assert(fingerprint("darwin", {}) == nil)
    assert(fingerprint("linux", { ["Node SDK/include/node/node_version.h"] = "#define NODE_MAJOR_VERSION 22" }) == nil)
    assert(fingerprint("windows", { ["Node SDK/node.exe"] = "" }) == nil)
end)
-- Detect lists the installs of nvm, mise, asdf, Homebrew and winget, so
-- that `vfox link --detect nodejs` can link them. Shims are never listed.
dofile("hooks/detect.lua")
--- Run Detect with a stubbed home, directory listings, file checks and
--- `node --version` answers. `env` maps variable names to values, `false`
--- unsets one; `listing` maps a parent to its entry names; `existing` maps
--- a path to true; `outputs` maps a node binary to its `--version` output.
local function with_detect_fs(env, listing, existing, outputs, fn)
    local saved_getenv, saved_list, saved_exists, saved_capture =
        os.getenv, util.list_dir, util.file_exists, util.capture
    os.getenv = function(key)
        local value = env[key]
        if value ~= nil then
            if value == false then
                return nil
            end
            return value
        end
        -- Keep discovery fixtures independent of managers installed on the test host.
        if
            key == "NVM_DIR"
            or key == "XDG_CONFIG_HOME"
            or key == "MISE_DATA_DIR"
            or key == "XDG_DATA_HOME"
            or key == "ASDF_DATA_DIR"
        then
            return nil
        end
        return saved_getenv(key)
    end
    util.list_dir = function(dir)
        local names = listing[dir]
        if names == nil then
            return {}
        end
        return names
    end
    util.file_exists = function(path)
        return existing[path] == true
    end
    util.capture = function(command)
        for _, item in ipairs(outputs) do
            if command:find(item.bin, 1, true) then
                return item.out, item.status
            end
        end
        return "", 1
    end
    local ok, err = pcall(fn)
    os.getenv, util.list_dir, util.file_exists, util.capture = saved_getenv, saved_list, saved_exists, saved_capture
    assert(ok, err)
end
test("detect finds versioned Homebrew formulae and ignores similarly named ones", function()
    RUNTIME = { osType = "darwin", archType = "arm64" }
    local cellar = "/opt/homebrew/Cellar"
    local keg = cellar .. "/node@22/22.23.2_1"
    local node = keg .. "/bin/node"
    local other = cellar .. "/node@22-tools/1.0/bin/node"
    local listing = {
        [cellar] = { "node@22", "node@22-tools" },
        [cellar .. "/node@22"] = { "22.23.2_1" },
        [cellar .. "/node@22-tools"] = { "1.0" },
    }
    local existing = { [node] = true, [other] = true }
    local outputs = {
        { bin = node, out = "v22.23.2\n", status = 0 },
        { bin = other, out = "v22.0.0\n", status = 0 },
    }
    with_detect_fs({}, listing, existing, outputs, function()
        local found = PLUGIN:Detect({})
        assert(#found == 1, "one install, got " .. #found)
        assert(found[1].path == keg, tostring(found[1].path))
        assert(found[1].version == "22.23.2", tostring(found[1].version))
        assert(found[1].note == "homebrew", tostring(found[1].note))
    end)
end)
test("detect finds the installs of nvm, mise, asdf and homebrew", function()
    RUNTIME = { osType = "linux", archType = "amd64" }
    local home = "/home/u"
    local nvm, mise, asdf =
        home .. "/.nvm/versions/node", home .. "/.local/share/mise/installs/node", home .. "/.asdf/installs/nodejs"
    local function bin(dir)
        return dir .. "/bin/node"
    end
    local listing = {
        [nvm] = { "v22.14.0", "lts-iron", "v20.19.0", "broken" },
        [mise] = { "22.0.0" },
        [asdf] = { "22.13.0" },
        ["/opt/homebrew/Cellar/node"] = { "24.5.0", "unreadable" },
    }
    local existing = {
        [bin(nvm .. "/v22.14.0")] = true,
        [bin(nvm .. "/v20.19.0")] = true,
        [bin(nvm .. "/broken")] = true,
        [bin(mise .. "/22.0.0")] = true,
        [bin(asdf .. "/22.13.0")] = true,
        [bin("/opt/homebrew/Cellar/node/24.5.0")] = true,
        [bin("/opt/homebrew/Cellar/node/unreadable")] = true,
    }
    local outputs = {
        { bin = bin(nvm .. "/v22.14.0"), out = "v22.14.0\n", status = 0 },
        { bin = bin(nvm .. "/v20.19.0"), out = "v20.19.0\n", status = 0 },
        { bin = bin(nvm .. "/broken"), out = "Segmentation fault\n", status = 139 },
        { bin = bin(mise .. "/22.0.0"), out = "v22.0.0\n", status = 0 },
        { bin = bin(asdf .. "/22.13.0"), out = "v22.13.0\n", status = 0 },
        { bin = bin("/opt/homebrew/Cellar/node/24.5.0"), out = "v24.5.0\n", status = 0 },
        { bin = bin("/opt/homebrew/Cellar/node/unreadable"), out = "v24\n", status = 0 },
    }
    with_detect_fs({ HOME = home }, listing, existing, outputs, function()
        local found = PLUGIN:Detect({})
        local want = {
            { version = "22.14.0", path = nvm .. "/v22.14.0", note = "nvm" },
            { version = "20.19.0", path = nvm .. "/v20.19.0", note = "nvm" },
            { version = "22.0.0", path = mise .. "/22.0.0", note = "mise" },
            { version = "22.13.0", path = asdf .. "/22.13.0", note = "asdf" },
            { version = "24.5.0", path = "/opt/homebrew/Cellar/node/24.5.0", note = "homebrew" },
        }
        assert(#found == #want, "five installs, got " .. #found)
        for i, item in ipairs(want) do
            assert(found[i].version == item.version, tostring(found[i].version))
            assert(found[i].path == item.path, tostring(found[i].path))
            assert(found[i].note == item.note, tostring(found[i].note))
        end
    end)
end)
test("detect links the mise release even when its aliases come first", function()
    RUNTIME = { osType = "linux", archType = "amd64" }
    local mise = "/data/mise/installs/node"
    local names = { "22", "22.14", "latest", "lts-jod", "22.14.0" }
    local existing, outputs = {}, {}
    for _, name in ipairs(names) do
        local node = mise .. "/" .. name .. "/bin/node"
        existing[node] = true
        table.insert(outputs, { bin = node, out = "v22.14.0\n", status = 0 })
    end
    local env = { HOME = "/home/u", MISE_DATA_DIR = "/data/mise" }
    with_detect_fs(env, { [mise] = names }, existing, outputs, function()
        local found = PLUGIN:Detect({})
        assert(#found == 1, "one entry, got " .. #found)
        assert(found[1].path == mise .. "/22.14.0", tostring(found[1].path))
    end)
end)
test("detect looks in MISE_DATA_DIR and ASDF_DATA_DIR when set", function()
    RUNTIME = { osType = "linux", archType = "amd64" }
    local function bin(dir)
        return dir .. "/bin/node"
    end
    local listing = {
        ["/data/mise/installs/node"] = { "22.0.0" },
        ["/data/asdf/installs/nodejs"] = { "22.13.0" },
    }
    local existing = {
        [bin("/data/mise/installs/node/22.0.0")] = true,
        [bin("/data/asdf/installs/nodejs/22.13.0")] = true,
    }
    local outputs = {
        { bin = bin("/data/mise/installs/node/22.0.0"), out = "v22.0.0\n", status = 0 },
        { bin = bin("/data/asdf/installs/nodejs/22.13.0"), out = "v22.13.0\n", status = 0 },
    }
    local env = { HOME = "/home/u", MISE_DATA_DIR = "/data/mise", ASDF_DATA_DIR = "/data/asdf" }
    with_detect_fs(env, listing, existing, outputs, function()
        local found = PLUGIN:Detect({})
        assert(#found == 2, "two installs, got " .. #found)
        assert(found[1].path == "/data/mise/installs/node/22.0.0", tostring(found[1].path))
        assert(found[2].path == "/data/asdf/installs/nodejs/22.13.0", tostring(found[2].path))
    end)
end)
for _, case in ipairs({
    { name = "NVM_DIR", env = { NVM_DIR = "/custom nvm" }, root = "/custom nvm/versions/node", source = "nvm" },
    {
        name = "XDG_CONFIG_HOME",
        env = { XDG_CONFIG_HOME = "/custom config" },
        root = "/custom config/nvm/versions/node",
        source = "nvm",
    },
    {
        name = "XDG_CONFIG_HOME when NVM_DIR is empty",
        env = { NVM_DIR = "", XDG_CONFIG_HOME = "/custom config" },
        root = "/custom config/nvm/versions/node",
        source = "nvm",
    },
    {
        name = "NVM_DIR matches XDG_CONFIG_HOME",
        env = { NVM_DIR = "/custom config/nvm", XDG_CONFIG_HOME = "/custom config" },
        root = "/custom config/nvm/versions/node",
        source = "nvm",
    },
    {
        name = "explicit NVM_DIR without HOME",
        env = { NVM_DIR = "/custom nvm", HOME = false },
        root = "/custom nvm/versions/node",
        source = "nvm",
    },
    {
        name = "XDG_DATA_HOME",
        env = { XDG_DATA_HOME = "/custom data" },
        root = "/custom data/mise/installs/node",
        source = "mise",
    },
    {
        name = "empty overrides",
        env = { MISE_DATA_DIR = "", XDG_DATA_HOME = "/custom data" },
        root = "/custom data/mise/installs/node",
        source = "mise",
    },
}) do
    test("detect uses " .. case.name, function()
        RUNTIME = { osType = "linux", archType = "amd64" }
        if case.env.HOME == nil then
            case.env.HOME = "/home/u"
        end
        local entry = case.source == "nvm" and "v22.1.0" or "22.1.0"
        local path = case.root .. "/" .. entry
        local bin = path .. "/bin/node"
        with_detect_fs(case.env, { [case.root] = { entry } }, { [bin] = true }, {
            { bin = bin, out = "v22.1.0\n", status = 0 },
        }, function()
            local found = PLUGIN:Detect({})
            assert(#found == 1, "one install, got " .. #found)
            assert(found[1].path == path, tostring(found[1].path))
            assert(found[1].version == "22.1.0")
            assert(found[1].note == case.source)
        end)
    end)
end
test("detect prefers NVM_DIR and retains other nvm roots, without duplicate releases", function()
    RUNTIME = { osType = "darwin", archType = "arm64" }
    local custom, config, legacy = "/nvm/versions/node", "/config/nvm/versions/node", "/home/u/.nvm/versions/node"
    local listing = { [custom] = { "v22.1.0" }, [config] = { "v22.1.0" }, [legacy] = { "v20.1.0" } }
    local existing, outputs = {}, {}
    for root, entries in pairs(listing) do
        for _, entry in ipairs(entries) do
            local bin = root .. "/" .. entry .. "/bin/node"
            existing[bin] = true
            table.insert(outputs, { bin = bin, out = entry .. "\n", status = 0 })
        end
    end
    with_detect_fs(
        { HOME = "/home/u", NVM_DIR = "/nvm", XDG_CONFIG_HOME = "/config" },
        listing,
        existing,
        outputs,
        function()
            local found = PLUGIN:Detect({})
            assert(#found == 2, "two distinct releases, got " .. #found)
            assert(found[1].path == custom .. "/v22.1.0")
            assert(found[2].path == legacy .. "/v20.1.0")
        end
    )
end)
test("detect gives MISE_DATA_DIR priority over XDG_DATA_HOME", function()
    RUNTIME = { osType = "linux", archType = "amd64" }
    local roots = { "/explicit/installs/node", "/xdg/mise/installs/node", "/home/u/.local/share/mise/installs/node" }
    local listing, existing, outputs = {}, {}, {}
    for i, root in ipairs(roots) do
        local release = "22." .. i .. ".0"
        local bin = root .. "/" .. release .. "/bin/node"
        listing[root] = { release }
        existing[bin] = true
        table.insert(outputs, { bin = bin, out = "v" .. release .. "\n", status = 0 })
    end
    with_detect_fs(
        { HOME = "/home/u", MISE_DATA_DIR = "/explicit", XDG_DATA_HOME = "/xdg" },
        listing,
        existing,
        outputs,
        function()
            local found = PLUGIN:Detect({})
            assert(#found == 1, "one configured mise root, got " .. #found)
            assert(found[1].path == roots[1] .. "/22.1.0")
        end
    )
end)
test("detect keeps the first of two installs of one release", function()
    RUNTIME = { osType = "linux", archType = "amd64" }
    local home = "/home/u"
    local nvm = home .. "/.nvm/versions/node"
    local function bin(dir)
        return dir .. "/bin/node"
    end
    local listing = {
        [nvm] = { "v22.14.0" },
        ["/opt/homebrew/Cellar/node"] = { "22.14.0" },
    }
    local existing = {
        [bin(nvm .. "/v22.14.0")] = true,
        [bin("/opt/homebrew/Cellar/node/22.14.0")] = true,
    }
    local outputs = {
        { bin = bin(nvm .. "/v22.14.0"), out = "v22.14.0\n", status = 0 },
        { bin = bin("/opt/homebrew/Cellar/node/22.14.0"), out = "v22.14.0\n", status = 0 },
    }
    with_detect_fs({ HOME = home }, listing, existing, outputs, function()
        local found = PLUGIN:Detect({})
        assert(#found == 1, "one entry, got " .. #found)
        assert(found[1].version == "22.14.0", tostring(found[1].version))
        assert(found[1].path == nvm .. "/v22.14.0", tostring(found[1].path))
        assert(found[1].note == "nvm", tostring(found[1].note))
    end)
end)
test("detect finds mise, nvm and winget installs on windows", function()
    RUNTIME = { osType = "windows", archType = "amd64" }
    local localappdata, appdata, program_files =
        "C:\\Users\\u\\AppData\\Local", "C:\\Users\\u\\AppData\\Roaming", "C:\\Program Files"
    local listing = {
        [localappdata .. "\\mise\\installs\\node"] = { "22", "22.0.0", "empty" },
        [appdata .. "\\nvm"] = { "v20.19.0" },
    }
    local existing = {
        [localappdata .. "\\mise\\installs\\node\\22\\bin\\node.exe"] = true,
        [localappdata .. "\\mise\\installs\\node\\22.0.0\\bin\\node.exe"] = true,
        [appdata .. "\\nvm\\v20.19.0\\node.exe"] = true,
        [program_files .. "\\nodejs\\node.exe"] = true,
    }
    local outputs = {
        { bin = localappdata .. "\\mise\\installs\\node\\22\\bin\\node.exe", out = "v22.0.0\r\n", status = 0 },
        { bin = localappdata .. "\\mise\\installs\\node\\22.0.0\\bin\\node.exe", out = "v22.0.0\r\n", status = 0 },
        { bin = appdata .. "\\nvm\\v20.19.0\\node.exe", out = "v20.19.0\r\n", status = 0 },
        { bin = program_files .. "\\nodejs\\node.exe", out = "v24.5.0\r\n", status = 0 },
    }
    local env = { LOCALAPPDATA = localappdata, APPDATA = appdata, ProgramFiles = program_files }
    with_detect_fs(env, listing, existing, outputs, function()
        local found = PLUGIN:Detect({})
        local want = {
            { version = "22.0.0", path = localappdata .. "\\mise\\installs\\node\\22.0.0\\bin", note = "mise" },
            { version = "20.19.0", path = appdata .. "\\nvm\\v20.19.0", note = "nvm" },
            { version = "24.5.0", path = program_files .. "\\nodejs", note = "winget" },
        }
        assert(#found == #want, "three installs, got " .. #found)
        for i, item in ipairs(want) do
            assert(found[i].version == item.version, tostring(found[i].version))
            assert(found[i].path == item.path, tostring(found[i].path))
            assert(found[i].note == item.note, tostring(found[i].note))
        end
    end)
end)
test("detect finds nothing without installs", function()
    RUNTIME = { osType = "linux", archType = "amd64" }
    local env = { HOME = false, MISE_DATA_DIR = false, ASDF_DATA_DIR = false }
    with_detect_fs(env, {}, {}, {}, function()
        assert(#PLUGIN:Detect({}) == 0)
    end)
    RUNTIME = { osType = "windows", archType = "amd64" }
    local wenv = { LOCALAPPDATA = false, APPDATA = false, NVM_HOME = false, ProgramFiles = "C:\\None" }
    with_detect_fs(wenv, {}, {}, {}, function()
        assert(#PLUGIN:Detect({}) == 0)
    end)
end)
test("list_dir reads ls -1 and dir /b output", function()
    RUNTIME = { osType = "linux", archType = "amd64" }
    local result = {}
    with_util({
        capture = function(command)
            result.command = command
            return "v22.14.0\nv20.19.0\n", 0
        end,
    }, function()
        result.names = util.list_dir("/home/u/.nvm/versions/node")
    end)
    assert(result.command == "ls -1 '/home/u/.nvm/versions/node'", tostring(result.command))
    assert(#result.names == 2 and result.names[2] == "v20.19.0", tostring(result.names[2]))
    RUNTIME = { osType = "windows", archType = "amd64" }
    with_util({
        capture = function(command)
            result.command = command
            return "v20.19.0\r\n22.0.0\r\n", 0
        end,
    }, function()
        result.names = util.list_dir("C:\\Users\\u\\AppData\\Roaming\\nvm")
    end)
    assert(result.command == 'dir /b "C:\\Users\\u\\AppData\\Roaming\\nvm"', tostring(result.command))
    assert(#result.names == 2 and result.names[1] == "v20.19.0", tostring(result.names[1]))
    with_util({
        capture = function()
            return nil, nil
        end,
    }, function()
        assert(#util.list_dir("/no-such-dir") == 0)
    end)
    with_util({
        capture = function()
            return "ls: cannot access '/no-such-dir': No such file\n", 2
        end,
    }, function()
        assert(#util.list_dir("/no-such-dir") == 0)
    end)
    assert(#util.list_dir("") == 0 and #util.list_dir(nil) == 0)
end)
test("home_dir follows the platform", function()
    RUNTIME = { osType = "linux", archType = "amd64" }
    local saved_getenv = os.getenv
    os.getenv = function(key)
        if key == "HOME" then
            return "/home/u"
        end
        return saved_getenv(key)
    end
    assert(util.home_dir() == "/home/u")
    os.getenv = function(key)
        if key == "HOME" then
            return ""
        end
        return saved_getenv(key)
    end
    assert(util.home_dir() == nil)
    RUNTIME = { osType = "windows", archType = "amd64" }
    os.getenv = function(key)
        local values = { USERPROFILE = "C:\\Users\\u", HOMEDRIVE = "C:", HOMEPATH = "\\Users\\u" }
        if values[key] ~= nil then
            return values[key]
        end
        return saved_getenv(key)
    end
    assert(util.home_dir() == "C:\\Users\\u")
    os.getenv = function(key)
        if key == "USERPROFILE" then
            return ""
        end
        local values = { HOMEDRIVE = "C:", HOMEPATH = "\\Users\\u" }
        if values[key] ~= nil then
            return values[key]
        end
        return saved_getenv(key)
    end
    assert(util.home_dir() == "C:\\Users\\u")
    os.getenv = saved_getenv
end)
test("version_prefix reads what a version file asks for", function()
    local accepted = {
        ["22"] = { 22 },
        ["22.23"] = { 22, 23 },
        ["22.23.3"] = { 22, 23, 3 },
        ["22.x"] = { 22 },
        ["22.X"] = { 22 },
        ["22.x.x"] = { 22 },
        ["22.23.*"] = { 22, 23 },
    }
    for text, want in pairs(accepted) do
        local got = util.version_prefix(text)
        assert(got ~= nil and #got == #want, text)
        for i, number in ipairs(want) do
            assert(got[i] == number, text)
        end
    end
    for _, text in ipairs({ "", "x", "*", "node", "lts/jod", ">=20", "22.x.1", "22..3", "22.", ".22", "22.2a", "v22" }) do
        assert(util.version_prefix(text) == nil, "should not read " .. text)
    end
end)
test("newest_matching compares numbers", function()
    local versions = { "22.9.0", "22.3.0", "22.23.3", "20.20.2", "x.y.z" }
    assert(util.newest_matching(versions, { 22 }) == "22.23.3")
    assert(util.newest_matching(versions, { 22, 3 }) == "22.3.0")
    assert(util.newest_matching(versions, { 22, 2 }) == nil)
    assert(util.newest_matching(versions, { 18 }) == nil)
    assert(util.newest_matching(nil, { 22 }) == nil)
end)
test("getBaseUrl drops trailing slashes", function()
    local saved = os.getenv
    local mirror = nil
    os.getenv = function(key)
        if key == "VFOX_NODEJS_MIRROR" then
            return mirror
        end
        return saved(key)
    end
    local ok, err = pcall(function()
        assert(util.getBaseUrl() == "https://nodejs.org/dist")
        mirror = ""
        assert(util.getBaseUrl() == "https://nodejs.org/dist")
        mirror = "https://npmmirror.com/mirrors/node"
        assert(util.getBaseUrl() == "https://npmmirror.com/mirrors/node")
        mirror = "https://npmmirror.com/mirrors/node/"
        assert(util.getBaseUrl() == "https://npmmirror.com/mirrors/node")
        mirror = "https://npmmirror.com/mirrors/node//"
        assert(util.getBaseUrl() == "https://npmmirror.com/mirrors/node")
        assert(select("#", util.getBaseUrl()) == 1, "the count of gsub must not leak out")
    end)
    os.getenv = saved
    assert(ok, err)
end)
test("capture runs a command and returns what it printed", function()
    local output, status = util.capture("echo hi")
    assert(output == "hi\n", tostring(output))
    assert(status == 0 or status == nil, tostring(status))
end)
-- vfox downloads the package itself and, unless PreInstall says otherwise, with
-- Go's User-Agent, which Huawei Cloud, TUNA, USTC and BFSU answer with an error
-- page. The plugin's own requests carry `vfox/<vfox> vfox-nodejs/<plugin>`
-- (seen on a local server under vfox 1.0.13), and the download sends the same.
local function with_identity(plugin_name, plugin_version, vfox_version, fn)
    local saved_name, saved_version, saved_runtime = PLUGIN.name, PLUGIN.version, RUNTIME
    PLUGIN.name, PLUGIN.version = plugin_name, plugin_version
    RUNTIME = { osType = "linux", archType = "amd64", envType = "gnu", version = vfox_version }
    local ok, err = pcall(fn)
    PLUGIN.name, PLUGIN.version, RUNTIME = saved_name, saved_version, saved_runtime
    assert(ok, err)
end
test("download_headers names vfox and the plugin like the plugin's own requests", function()
    with_identity("nodejs", "0.5.3", "1.0.13", function()
        assert(util.download_headers()["User-Agent"] == "vfox/1.0.13 vfox-nodejs/0.5.3")
    end)
    -- Whatever vfox leaves out is left out of the name too.
    with_identity("nodejs", "0.5.3", nil, function()
        assert(util.download_headers()["User-Agent"] == "vfox-nodejs/0.5.3")
    end)
    with_identity("nodejs", "0.5.3", "", function()
        assert(util.download_headers()["User-Agent"] == "vfox-nodejs/0.5.3")
    end)
    with_identity("nodejs", nil, "1.0.13", function()
        assert(util.download_headers()["User-Agent"] == "vfox/1.0.13 vfox-nodejs")
    end)
    with_identity(nil, nil, nil, function()
        assert(util.download_headers()["User-Agent"] == "vfox-nodejs")
    end)
end)
test("the package is downloaded with the User-Agent of vfox", function()
    with_identity("nodejs", "0.5.3", "1.0.13", function()
        local filename = "node-v20.16.0-linux-x64.tar.gz"
        state.response = { status_code = 200, body = string.rep("a", 64) .. "  " .. filename .. "\n" }
        local result = PLUGIN:PreInstall({ version = "20.16.0" })
        assert(result.headers["User-Agent"] == "vfox/1.0.13 vfox-nodejs/0.5.3", result.headers["User-Agent"])
    end)
end)
test("shell_quote quotes one word", function()
    assert(util.shell_quote("a b") == "'a b'")
    assert(util.shell_quote("it's") == "'it'\\''s'")
end)
test("library hints follow the distribution", function()
    local function on(existing, fn)
        with_util({
            file_exists = function(path)
                return existing[path] == true
            end,
        }, fn)
    end
    on({ ["/etc/alpine-release"] = true }, function()
        assert(util.package_manager() == "apk")
        assert(util.library_package_hint("libstdc++.so.6") == "the libstdc++ system package")
        assert(util.install_command("libatomic.so.1") == "apk add libatomic")
    end)
    on({ ["/etc/openwrt_release"] = true }, function()
        assert(util.package_manager() == "opkg")
        assert(util.library_package_hint("libstdc++.so.6") == "the libstdcpp system package")
        assert(util.install_command("libstdc++.so.6") == "opkg install libstdcpp")
    end)
    on({}, function()
        assert(util.package_manager() == nil)
        assert(util.library_package_hint("libstdc++.so.6") == "the libstdc++ system package (libstdcpp on OpenWrt)")
        assert(util.library_package_hint("libatomic.so.1") == "the libatomic system package")
        assert(util.library_package_hint("libfoo.so.2") == "the libfoo.so.2 shared library")
        assert(util.install_command("libatomic.so.1") == nil)
    end)
end)
os.remove(lts_cache_file)
os.remove(lts_cache_file .. ".tmp")
print(state.passed .. " passed, " .. state.failed .. " failed")
assert(state.failed == 0)
