# Changes

[中文](zh-CN/changes.md) | [English](changes.md)

What changed in each release, as a user notices it. GitHub's
[release pages](https://github.com/version-fox/vfox-nodejs/releases) list the
pull requests.

## Unreleased

- `vfox link --detect nodejs` finds fnm releases on Linux, macOS and Windows
  and the Scoop apps `nodejs` and `nodejs-lts` on Windows. It links the
  version directory and skips Scoop's moving `current` alias.
  See [managers.md](managers.md#fnm)
  ([#69](https://github.com/version-fox/vfox-nodejs/issues/69)).

- CI now checks that mise can install Node.js through this plugin and that
  vfox can link Node.js installed by mise on Linux, macOS and Windows.
  See [e2e.md](e2e.md#mise)
  ([#72](https://github.com/version-fox/vfox-nodejs/issues/72)).

- `vfox doctor` reports a change of Node.js release in a linked directory.
  For Windows installs without a usable version header, it compares the
  size of `node.exe` and its PE build timestamp when available. See [managers.md](managers.md)
  ([#57](https://github.com/version-fox/vfox-nodejs/issues/57)).
- `vfox link --detect nodejs` now finds Homebrew installs of `node@22`,
  `node@24` and other versioned formulae alongside `node`.
  See [managers.md](managers.md#homebrew)
  ([#56](https://github.com/version-fox/vfox-nodejs/issues/56)).
- On glibc Linux with `musl-tools` installed, `vfox install` keeps the glibc
  build when the system's `/usr/bin/getconf` confirms glibc. Release 0.5.6
  chose the musl build because it found the extra loader.
  See [musl.md](musl.md#detection-and-override)
  ([#54](https://github.com/version-fox/vfox-nodejs/issues/54),
  [#64](https://github.com/version-fox/vfox-nodejs/pull/64)).
- `vfox use` keeps a name that is installed or linked exactly as typed, even
  when it is also a shorthand prefix of another installed release (for example,
  a link named `22` or `22.23` next to `22.23.3`). Release 0.5.6 expanded any
  non-semver name through the shorthand map, so `vfox use nodejs@22` selected
  `22.23.3` instead of the linked `22`. See [versions.md](versions.md#using)
  ([#60](https://github.com/version-fox/vfox-nodejs/issues/60),
  [#63](https://github.com/version-fox/vfox-nodejs/pull/63)).
- Exact releases in `.nvmrc` and `.node-version` now resolve without an index
  request. If an index request for a prefix or LTS line fails, the plugin uses
  the newest installed match. See [nvmrc.md](nvmrc.md#the-strategy-decides)
  ([#59](https://github.com/version-fox/vfox-nodejs/issues/59)).
- `vfox link --detect nodejs` now links the full release directory in mise.
  A new link to `22.14.0` keeps running that version when mise moves its
  `22` alias to `22.15.0`. See [managers.md](managers.md#mise)
  ([#55](https://github.com/version-fox/vfox-nodejs/issues/55)).
- When another `node` comes first in `PATH`, the plugin now covers Scoop,
  nvm for Windows and versioned Homebrew formulae. A directory named
  `nodejs` alone no longer triggers a winget hint. See
  [managers.md](managers.md)
  ([#58](https://github.com/version-fox/vfox-nodejs/issues/58)).

## 0.5.6 (2026-11-10)

- `.nvmrc` and `.node-version` switch back to the global release when you leave
  for a directory with no config at all, on vfox 1.1.0 and later. vfox tracks
  version files itself from 1.1.0
  ([version-fox/vfox#745](https://github.com/version-fox/vfox/issues/745),
  fixed by [version-fox/vfox#748](https://github.com/version-fox/vfox/pull/748)),
  so the plugin no longer removes `env-state.json` whenever vfox reads such a
  file, and a prompt with nothing changed reuses the kept result. Release 0.5.5
  works the environment out again at every prompt in such a directory and never
  switches back on the way out. On vfox before 1.1.0 the file only applies when
  a shell starts in its directory. See [nvmrc.md](nvmrc.md#when-the-file-is-read)
  ([#46](https://github.com/version-fox/vfox-nodejs/issues/46),
  [#50](https://github.com/version-fox/vfox-nodejs/pull/50)).

## 0.5.5 (2026-11-10)

- On vfox 1.1.0 and later a `node` that shadows vfox's is reported by vfox
  itself with the plugin's hint, instead of the plugin's `Note:`. Release
  0.5.4 prints `Note: <shadowing node> comes before vfox in PATH, ...` from
  `PreUse` on every vfox, so with the new vfox the same shadowing prints
  both the core warning and the plugin note. The plugin now declares
  `PLUGIN.shadowHints` for pnpm, mise, asdf, nvm, Homebrew and winget (each
  with its handoff command and a link to `docs/pnpm.md` or
  `docs/managers.md`) and keeps its own `Note:` for vfox before 1.1.0
  only, which ignores the new metadata field. See [pnpm.md](pnpm.md),
  [managers.md](managers.md) and
  [troubleshooting.md](troubleshooting.md)
  ([#48](https://github.com/version-fox/vfox-nodejs/pull/48)).
- `vfox link --detect nodejs` links the Node.js already on the machine
  instead of downloading another copy: the nvm, mise, asdf and Homebrew
  Cellar directories with a working `node` in them, and the winget
  directory on Windows, each under the plain release number the binary
  reports. Shims, pnpm's global runtime and copies without a versioned
  home are skipped. See [managers.md](managers.md)
  ([#48](https://github.com/version-fox/vfox-nodejs/pull/48)).

## 0.5.4 (2026-11-04)

- `vfox install nodejs@latest` installs the newest release again, and
  `vfox search nodejs` no longer lists pre-releases. Since 2026-10-29 the index
  of nodejs.org has `27.0.0-alpha.0.0.0` as its newest entry. Release 0.5.3
  lists it first, so `latest` resolves to it and the install ends with
  `version not found for provided version 27.0.0-alpha.0.0.0`. `nodejs@26` and
  the other numbers work. Only releases of three numbers are listed now. See
  [versions.md](versions.md#installing)
  ([#43](https://github.com/version-fox/vfox-nodejs/pull/43)).
- Huawei Cloud, TUNA, USTC and BFSU work as mirrors. Release 0.5.3 leaves the
  download of the package to vfox, which asks with the `User-Agent` of Go's HTTP
  client, and these four answer that with an error page, or with nothing, in
  place of the file (HTTP 418, 403, 204 and 403): the install ends in `checksum
  error`. The plugin now has vfox download with the `User-Agent` of its own
  requests, `vfox/1.0.13 vfox-nodejs/0.5.4` under vfox 1.0.13, and all of the
  mirrors of [mirror.md](mirror.md#mirrors-that-work) install 24.21.0. China
  Telecom Cloud, `https://mirrors.ctyun.cn/nodejs-release`, is in that list now
  ([#45](https://github.com/version-fox/vfox-nodejs/pull/45)).
- The plugin learns the LTS lines from the version index, so a line that
  Node.js promotes later needs no release of the plugin. It keeps what it
  learned in `.lts-cache` next to the plugin. It writes the file when
  `vfox search`, or an install of `latest` or of a major, reads the index, and
  when an install of an exact release finds the file missing or a day old. It
  reads it for `lts/<codename>`, `lts` and `lts/*` under `specified` and
  `latest_installed`, without any request. Before it has learned anything, or
  where it cannot write the file, it uses a table of the codenames, which now
  ends at Lithium (26): Node.js 26 entered long-term support on 2026-10-28.
  Release 0.5.3 has the table only, and it ends at Krypton (24), so there
  `lts/lithium` selects nothing under `latest_installed`, and `lts` and `lts/*`
  select a 24.x. See [lts.md](lts.md#what-this-plugin-understands)
  ([#44](https://github.com/version-fox/vfox-nodejs/pull/44)).
- A `.nvmrc` or `.node-version` in UTF-16, or in UTF-8 with a byte order mark,
  is read. Windows PowerShell 5.1 writes the first with `>` and `Out-File`, and
  the second with `-Encoding UTF8`. Release 0.5.3 reads the bytes as they are,
  so no release matches the text and vfox says nothing. See
  [nvmrc.md](nvmrc.md#what-the-file-may-hold)
  ([#44](https://github.com/version-fox/vfox-nodejs/pull/44)).
- `.nvmrc` and `.node-version` are read at every prompt in their directory, so a
  `cd` into it switches, and a change of the file takes effect at the next
  prompt. Release 0.5.3 reads them when a shell starts in the directory and not
  after a `cd`, because vfox 1.0.13 keeps the first result it worked out for the
  shell and does not track version files. The plugin now removes that result
  whenever vfox asks it to read such a file. A `cd` out of the directory into
  one with no config at all does not switch back yet, and a `.vfox.toml` always
  did. See [nvmrc.md](nvmrc.md#when-the-file-is-read)
  ([#44](https://github.com/version-fox/vfox-nodejs/pull/44)). The cache is
  vfox's, and vfox has been asked to fix it
  ([version-fox/vfox#745](https://github.com/version-fox/vfox/issues/745),
  tracked here as [#46](https://github.com/version-fox/vfox-nodejs/issues/46)).
- The documentation has a page of scenarios: the nvm-sh/nvm commands next to
  vfox's, Windows PowerShell 5.1 from scratch, one Node.js for a whole team,
  several projects in one shell, `vfox exec`, mirrors and editors. See
  [scenarios.md](scenarios.md)
  ([#44](https://github.com/version-fox/vfox-nodejs/pull/44)).

## 0.5.3 (2026-10-20)

- 32-bit ARM Linux installs the `linux-armv7l` package, which Node.js published
  up to 23.11.1: `vfox install nodejs@20` works there. vfox's `armv7` build
  reports `arm`, and release 0.5.2 asks for `linux-arm`, which does not exist, so
  every install on 32-bit ARM ends with `Node.js package
  node-v20.19.5-linux-arm.tar.gz is not listed in ...`. From 24 on there is no
  package, and the ARMv6 one is never chosen. See
  [platforms.md](platforms.md#not-supported)
  ([#41](https://github.com/version-fox/vfox-nodejs/pull/41)).
- On musl the install stops when the unpacked `node` cannot run for lack of a
  library. After the unpack the plugin runs `node --version` once, and the dynamic
  loader names what is missing. The musl packages of 26.8.0 and later need
  `libatomic`, which a stock Alpine does not have: the install ends with
  ``Node.js (musl build) requires the libatomic system package, which was not
  found on this system. Install it with `apk add libatomic` and reinstall.`` and
  nothing is registered. Release 0.5.2 checks for `libstdc++` only, so the
  install succeeds and `node` fails with `Error loading shared library
  libatomic.so.1`. The message about `libstdc++` names its command too, where
  release 0.5.2 says `It is normally installed automatically`. See
  [musl.md](musl.md#requirements)
  ([#41](https://github.com/version-fox/vfox-nodejs/pull/41)).
- `.nvmrc` and `.node-version` name a release by its numbers under
  `legacyVersionFile.strategy` `latest_installed` and `latest_available`. With
  22.9.0 and 22.23.3 installed, `22` selects 22.23.3, where release 0.5.2 selects
  22.9.0, because vfox lists the installed releases as text. `22.2` no longer
  matches 22.23.3. `22.x`, `22.x.x` and `22.*` mean 22, and release 0.5.2 selects
  nothing for `22.x`. Only a leading `v` is dropped, so `lts/<codename>` works for
  a codename with a `v` in it. Text that is no release number (`node`, `(`,
  `22[`) is left alone, where release 0.5.2 fails with `unfinished capture at
  EOS` and vfox hides the error. See
  [nvmrc.md](nvmrc.md#how-a-prefix-is-matched)
  ([#41](https://github.com/version-fox/vfox-nodejs/pull/41)).
- A failed request for `SHASUMS256.txt` says why: `get checksum failed: HTTP 404
  from https://nodejs.org/dist/v24.99.0/SHASUMS256.txt`, or the network error,
  such as `x509: certificate signed by unknown authority`. Release 0.5.2 prints
  `get checksum failed` and nothing else. See
  [troubleshooting.md](troubleshooting.md#messages-from-the-plugin)
  ([#41](https://github.com/version-fox/vfox-nodejs/pull/41)).
- `VFOX_NODEJS_MIRROR` may end in several slashes. Release 0.5.2 strips one
  ([#41](https://github.com/version-fox/vfox-nodejs/pull/41)).
- The documentation has a page for versions and names, platforms, `.nvmrc` and
  `.node-version`, npm, troubleshooting, development and the changes, and a
  Chinese version, see [README_CN.md](../README_CN.md)
  ([#41](https://github.com/version-fox/vfox-nodejs/pull/41)).
- The Windows e2e suite runs from the host through `tests/e2e/windows/run.ps1`,
  which replaces the Docker Compose runner. The script fetches PowerShell,
  PortableGit and Go into a cache that every combo container mounts read-only at
  `C:\tools`, so no image runs the PowerShell MSI and the Git installer any
  more, and CI starts all the Windows combos at once. See
  [e2e.md](e2e.md#windows-11)
  ([#40](https://github.com/version-fox/vfox-nodejs/pull/40)).

## 0.5.2 (2026-10-17)

- `vfox use` prints a note when another `node`, such as the one that `pnpm
  runtime set node -g` installs, comes before vfox in `PATH`, so that `node` does
  not run the release that was just selected. Before, `vfox use` reported
  `Now using` and `node -v` printed another version. See [pnpm.md](pnpm.md)
  ([#38](https://github.com/version-fox/vfox-nodejs/pull/38)).
- The Windows e2e jobs run against a home directory with a space in it, which
  needs vfox 1.0.13 ([#39](https://github.com/version-fox/vfox-nodejs/pull/39)).

## 0.5.1 (2026-10-17)

- Alpine, OpenWrt and other musl systems get the musl packages. Before, the glibc
  package was installed and `node` failed with `not found`. Where nodejs.org has
  no musl package, the plugin takes it from unofficial-builds.nodejs.org, which is
  all of arm64 and most of x64. `VFOX_NODEJS_LIBC` overrides the detection.
  An install without `libstdc++` fails with a message that names it. See
  [musl.md](musl.md)
  ([#31](https://github.com/version-fox/vfox-nodejs/pull/31),
  [#29](https://github.com/version-fox/vfox-nodejs/issues/29)).
- `.nvmrc` and `.node-version` work with `legacyVersionFile.strategy` set to
  `latest_installed` under vfox 1.x. Releases 0.3.0 to 0.5.0 call
  `ctx:getInstalledVersions()`, which vfox 1.x rejects with `expected 0 arguments
  for func() []string, got 1`, and vfox hides the error: the file selects
  nothing, even `22.23.3`. The default strategy, `specified`, was not affected
  ([#30](https://github.com/version-fox/vfox-nodejs/pull/30)).
- Under `latest_available`, `lts` and `lts/<codename>` are looked up in the version
  index, so a codename newer than the plugin keeps working. Krypton (24) is in the
  table that the other strategies use. See [lts.md](lts.md)
  ([#31](https://github.com/version-fox/vfox-nodejs/pull/31)).
- The repository has a container e2e suite for Linux, Alpine, Windows and WSL,
  and a dev container, see [e2e.md](e2e.md)
  ([#30](https://github.com/version-fox/vfox-nodejs/pull/30),
  [#33](https://github.com/version-fox/vfox-nodejs/pull/33),
  [#34](https://github.com/version-fox/vfox-nodejs/pull/34),
  [#37](https://github.com/version-fox/vfox-nodejs/pull/37)).

## 0.5.0 (2026-09-12)

- `vfox search nodejs` fails with `Failed to fetch Node.js versions: ...` when the
  index cannot be fetched. Before, it listed nothing and vfox cached the empty
  list ([#28](https://github.com/version-fox/vfox-nodejs/pull/28),
  [#16](https://github.com/version-fox/vfox-nodejs/issues/16)).
- 32-bit x86 asks for the `x86` package. Before it asked for `386`, which does not
  exist. An empty architecture from vfox stops the install with `Cannot determine
  Node.js package architecture from RUNTIME.archType`
  ([#28](https://github.com/version-fox/vfox-nodejs/pull/28),
  [#23](https://github.com/version-fox/vfox-nodejs/issues/23)).
- A package that `SHASUMS256.txt` does not list stops the install with `Node.js
  package ... is not listed in ...`. Before, vfox went on to a download without
  a checksum, which answered 404
  ([#28](https://github.com/version-fox/vfox-nodejs/pull/28)).
- `VFOX_NODEJS_MIRROR` may end in a slash. Before, the URLs had `//` in them
  ([#25](https://github.com/version-fox/vfox-nodejs/pull/25)).

## 0.4.1 (2025-09-29)

- Node.js 16.0.0 installs the arm64 package on Apple silicon. Before, 16 took the
  amd64 one, and only releases before 16 should. Those say `Note: Node.js
  versions below 16 do not support Apple Silicon (arm64), using x64 architecture
  with Rosetta 2` ([#21](https://github.com/version-fox/vfox-nodejs/pull/21)).

## 0.4.0 (2025-09-28)

- `.nvmrc` and `.node-version` follow `legacyVersionFile.strategy`. Before, they
  always used `latest_installed`. See [nvmrc.md](nvmrc.md)
  ([#17](https://github.com/version-fox/vfox-nodejs/pull/17)).
- `lts` and `lts/*` select the newest LTS line of the table, and `lts/jod` is
  known ([#17](https://github.com/version-fox/vfox-nodejs/pull/17)).
- An unknown version says `version not found for provided version <what you
  typed>`. Before, the hook failed with `cannot perform concat operation between
  string and nil` ([#14](https://github.com/version-fox/vfox-nodejs/pull/14)).

## 0.3.0 (2024-04-22)

- vfox reads `.nvmrc` and `.node-version`: exact versions, majors and
  `lts/<codename>`, see [nvmrc.md](nvmrc.md)
  ([#7](https://github.com/version-fox/vfox-nodejs/pull/7)).

## 0.2.x (2024-04)

- 0.2.2 (2024-04-09): `vfox use nodejs@20` and `nodejs@20.11` find the installed
  releases ([#6](https://github.com/version-fox/vfox-nodejs/pull/6)).
- 0.2.1 (2024-04-08): `vfox install nodejs@20` and `nodejs@20.11` install the
  newest release of the line. They failed before
  ([#5](https://github.com/version-fox/vfox-nodejs/pull/5)).
- 0.2.0 (2024-04-07): `VFOX_NODEJS_MIRROR`, see [mirror.md](mirror.md)
  ([#3](https://github.com/version-fox/vfox-nodejs/issues/3)). Apple silicon
  installs the amd64 package of Node.js 16 and earlier
  ([#4](https://github.com/version-fox/vfox-nodejs/issues/4)).

## 0.0.x and 0.1.x (2024-03 and 2024-04)

- 0.0.1 (2024-03-26) is the first release. `vfox search nodejs` failed in it, and
  works from 0.0.5. Installing a full release number, with the check of its
  SHA-256 sum, works from the start.
- 0.1.1 (2024-04-01) adds the lookup of a line for `vfox use`, which finds
  nothing until 0.2.2.
