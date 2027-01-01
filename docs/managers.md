# Other Node.js managers

[中文](zh-CN/managers.md) | [English](managers.md)

pnpm has its own page ([pnpm.md](pnpm.md)): `pnpm runtime set node -g`
puts a second `node` into `$PNPM_HOME/bin`. This page is for the same
problem from the other managers people commonly have next to vfox:
mise, asdf, nvm, fnm, Scoop, Homebrew and winget (or the official installer,
which puts `node` in the same place as winget).

The symptom is always the same: `vfox use nodejs@<version>` prints
`Now using`, `vfox current nodejs` agrees, but `node --version` prints
the other manager's version, because its `node` comes before vfox's in
`PATH` (`type -a node` lists it first). On vfox 1.1.0 and later vfox
warns itself and appends the plugin's hint for the manager it
recognizes; on older vfox the plugin prints its own `Note:`.

Pick at most one manager for `node` in a shell. The fastest way out is
`vfox link --detect nodejs` (needs vfox 1.1.0 or later, which has
`vfox link`): it asks the plugin for the real installs on this machine
and links what you pick. Nothing is downloaded or copied:

```sh
vfox link --detect nodejs
vfox use nodejs@22.14.0
```

It finds working installs in nvm, mise, asdf and the Homebrew Cellar
(including Intel's `/usr/local/Cellar/node`), plus winget on Windows.
Unreleased builds also find [fnm](#fnm) and [Scoop](#scoop). Each install
uses the release number the binary reports, so `vfox use 22` keeps working.
A release found twice links once, and what vfox installed already is skipped. It
never reports shims, pnpm's global runtime or copies without a
versioned home (a manual `/usr/local/bin/node`): link those by hand,
or hand `PATH` to vfox as below.

There are two roads per manager below. Road A, the default, hands
`PATH` to vfox without removing the other manager itself: its `node`
stops shadowing, and vfox installs and selects its own releases. Road B
keeps the files where they are and registers one of them with vfox:

```sh
vfox link nodejs@<name> <dir>
vfox use nodejs@<name>
```

`<dir>` is the SDK directory the plugin expects: the directory holding
`bin/` with `bin/node` in it on Linux and macOS, the directory holding
`node.exe` itself on Windows. `vfox link` checks that and refuses
anything else. Link the real install, never a shims directory
(`mise/shims`, `.asdf/shims`, `$PNPM_HOME/bin`): a shim is a
version-switching proxy, and pnpm's shim additionally ships no npm, so
a linked shim selects nothing stable. A linked version stays its
owner's: the other manager may upgrade or prune it underneath vfox
(`brew upgrade` replaces the Cellar directory, mise/asdf prune
installs). `vfox install --reinstall` does not apply to it, and
`vfox uninstall` removes the link only. Name a linked
install after the plain release number the binary reports (`22.14.0`),
so `vfox use 22` keeps selecting it; if vfox installed that release
already, just `vfox use` it instead of linking. A name may use letters,
digits, `.`, `_`, `+` and `-`, and must not be `latest`.

Unreleased: release 0.5.6 misses upgrades that leave the directory in place.
For new links, `vfox doctor nodejs@22.24.0` (use the name you linked) reports
`sdk.drift` if the release in `include/node/node_version.h` changes. On Linux
and macOS, installations without a readable version in that header are not
checked. On Windows, vfox falls back to the size of `node.exe` and the build
timestamp in its PE header when available. Two builds with the same values
look alike. The notice leaves the link as it is.

To record these values for an existing link, run
`vfox link --force nodejs@<name> <dir>` with its name and installation
directory. `vfox link --detect nodejs` skips existing links, even with
`--force`. See [changes.md](changes.md).

## mise

mise keeps shims in `~/.local/share/mise/shims/` (`%LOCALAPPDATA%\mise\shims\`
on Windows, e.g. `...\mise\shims\node.exe`) and the real installs in
`~/.local/share/mise/installs/node/<version>/`. `mise activate` puts the
shims first in `PATH`, so its `node` wins.

To let vfox own `node` (road A), drop the request and delete the
installs:

```sh
mise unuse -g node
mise uninstall --all node
```

In a project directory, `mise unuse node` edits that project's config
instead of the global one. Official reference:
[uninstall](https://mise.jdx.dev/cli/uninstall.html) and
[unuse](https://mise.jdx.dev/cli/unuse.html).

Or link one real install (road B). Avoid the shims directory.
`vfox link --detect nodejs` looks for full release directories such as
`22.14.0` under mise. It skips aliases
such as `22`, `22.14`, `latest` and `lts-jod` that mise can move.

Unreleased: release 0.5.6 can link an alias, so installing another release
with mise can change which `node` a linked version runs. To link a release
by hand, use its full directory name:

```sh
mise ls node
vfox link nodejs@22.0.0 ~/.local/share/mise/installs/node/22.0.0
vfox use nodejs@22.0.0
```

## asdf

asdf keeps shims in `~/.asdf/shims/` (`$ASDF_DATA_DIR/shims` when that
is set), e.g. `~/.asdf/shims/node`, and the real installs in
`~/.asdf/installs/nodejs/<version>/`. The shims directory is prepended
to `PATH`, so its `node` wins.

To let vfox own `node` (road A), uninstall the versions and drop the
pin:

```sh
asdf uninstall nodejs <version>
```

Then delete the `nodejs ...` line from `./.tool-versions` and
`~/.tool-versions` (or `asdf unset nodejs` on asdf 0.16+), and run
`asdf reshim nodejs` if a stale shim stays. Official reference:
[versions](https://asdf-vm.com/manage/versions.html) (uninstall and
shims on one page).

Or link one real install (road B); never the shims directory.
`vfox link --detect nodejs` finds these itself:

```sh
asdf list nodejs
asdf where nodejs 22.13.0
vfox link nodejs@22.13.0 ~/.asdf/installs/nodejs/22.13.0
vfox use nodejs@22.13.0
```

## nvm

[nvm for Windows](https://github.com/coreybutler/nvm-windows/tree/1.2.2)
uses a symlink such as `C:\nvm4w\nodejs`. Run `nvm off` to disable it and
`nvm on` to enable it again. The shell command below applies to nvm-sh.

nvm (nvm-sh) keeps versions in `~/.nvm/versions/node/v<version>/`, e.g.
`~/.nvm/versions/node/v22.14.0/bin/node`, and `nvm use` prepends that
`bin/` to `PATH`, so its `node` wins. Check with `nvm which current`.

To hand the current shell to vfox without deleting anything (road A),
run:

```sh
nvm deactivate
```

The installs stay for a later `nvm use`. `nvm unload` is stronger: it
also unloads the `nvm` function itself, so prefer `deactivate` for a
handoff. Official reference:
[restoring PATH](https://github.com/nvm-sh/nvm#restoring-path).

Or link one installed version (road B).
`vfox link --detect nodejs` finds these itself:

```sh
nvm which 22
vfox link nodejs@22.14.0 ~/.nvm/versions/node/v22.14.0
vfox use nodejs@22.14.0
```

## fnm

Unreleased. Release 0.5.6 needs a manual link (road B). With fnm, link
`node-versions/v<version>/installation` under `FNM_DIR`. This is the
directory that `vfox link --detect nodejs` now finds. If you want vfox to
manage `PATH`, remove the line that evaluates `fnm env` from your shell
startup file and open a new shell.

When `FNM_DIR` is empty or unset, the plugin looks in `$XDG_DATA_HOME/fnm`
or, if `XDG_DATA_HOME` is unset or empty, `~/.local/share/fnm` on Linux and
macOS. On macOS it also checks `~/Library/Application Support/fnm` for
older installs. On Windows the default is `%APPDATA%\fnm`.
With `FNM_DIR` empty or unset, all three platforms also check `~/.fnm`
(`%USERPROFILE%\.fnm` on Windows) for releases kept there by fnm.

## Scoop

Unreleased. Release 0.5.6 needs a manual link. On Windows,
`vfox link --detect nodejs` now looks for `apps\nodejs\<version>` and
`apps\nodejs-lts\<version>` under `%SCOOP%` (default `%USERPROFILE%\scoop`).
It skips `current` because that junction moves on upgrade. Keep the linked
version when cleaning up old releases. Other apps still need a manual link.

Run `scoop list nodejs` and match the app name to the directory under
`scoop\apps` in the warning. To let vfox own `node`, run
`scoop uninstall <app>` with that name, e.g. `scoop uninstall nodejs22`
for `scoop\apps\nodejs22\current\node.exe`. To keep the app, link its
version directory with `vfox link` (road B). See the
[Scoop commands](https://github.com/ScoopInstaller/Scoop/wiki/Commands).

## Homebrew

`vfox link --detect nodejs` finds both `node` and versioned formulae such as
`node@24`. It uses the version reported by the binary, so a Homebrew revision
like `22.23.2_1` links as `22.23.2`.

Unreleased: release 0.5.6 only checks `Cellar/node` and misses versioned
formulae. See [changes.md](changes.md).

Homebrew links `node` into its prefix: `/opt/homebrew/bin/node` on Apple
silicon, `/usr/local/bin/node` on Intel Macs,
`/home/linuxbrew/.linuxbrew/bin/node` on Linux. Whichever `node` is first
in `PATH` wins (`which -a node`).

For a keg-only formula like
[`node@22`](https://formulae.brew.sh/formula/node@22), remove the entry
ending in `opt/node@22/bin` from `PATH` in your shell startup file and
open a new shell. This applies to both Apple silicon and Intel Macs.

For the unversioned `node` formula, unlink it to keep the keg (road A).

```sh
brew unlink node
```

`brew link node` brings it back. To remove it fully, `brew uninstall
node`. The Intel prefix `/usr/local/bin/node` does not contain
`homebrew`, so there vfox warns without the Homebrew hint; the fix is
the same. Official reference:
[manpage](https://docs.brew.sh/Manpage) (`unlink`, `uninstall`).

Or link the Cellar directory (road B); a later `brew upgrade` replaces
it, so the link can dangle and need relinking.
`vfox link --detect nodejs` finds these itself:

```sh
ls $(brew --cellar node)
vfox link nodejs@24.5.0 /opt/homebrew/Cellar/node/24.5.0
vfox use nodejs@24.5.0
```

## winget and the official installer

Unreleased. The winget hint now matches `\Program Files\nodejs\` only.
Release 0.5.6 showed it for any path containing `nodejs`, even on Linux
and macOS. See [changes.md](changes.md).

[nvm for Windows 1.1.x](https://github.com/coreybutler/nvm-windows/blob/1.1.12/nvm.iss)
also used `C:\Program Files\nodejs` as its default symlink. Upgraded
installs can still use it. If this is your `NVM_SYMLINK`, run `nvm off`
to disable it. The uninstall steps below apply to the MSI.

winget runs the official MSI, which installs machine-wide to
`C:\Program Files\nodejs\`, e.g. `C:\Program Files\nodejs\node.exe`,
and appends that directory to the system `PATH`. The LTS line uses the
`OpenJS.NodeJS.LTS` package id instead of `OpenJS.NodeJS`.

To let vfox own `node` (road A), uninstall it (Add/Remove Programs runs
the same uninstaller):

```powershell
winget list --name Node.js
winget uninstall -e --id OpenJS.NodeJS
```

If the LTS line is installed, replace the id with
`OpenJS.NodeJS.LTS`. Open a new terminal afterwards so the stale `PATH`
entry is gone. Official download page:
[nodejs.org](https://nodejs.org/en/download).

Or link the directory (road B). An MSI upgrade replaces the files in place.
`vfox doctor` can report a change of size as described above.
`vfox link --detect nodejs` finds it itself; by hand:

```powershell
& "C:\Program Files\nodejs\node.exe" --version
vfox link nodejs@22.14.0 "C:\Program Files\nodejs"
vfox use nodejs@22.14.0
```
