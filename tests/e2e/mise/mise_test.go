// Copyright 2026 Han Li and contributors
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//   http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

// Package mise tests both directions of Node.js interoperability on the host.
package mise

import (
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"slices"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/version-fox/vfox-nodejs/tests/e2e/common"
)

// Each direction gets its own config, installs and working directory. In
// particular, the second test must use mise's built-in node backend.
func setup(t *testing.T) (repo, data string) {
	t.Helper()
	if testing.Short() {
		t.Skip("skip mise downloads in short mode")
	}
	repo, err := filepath.Abs("../../..")
	require.NoError(t, err)
	work, err := filepath.EvalSymlinks(t.TempDir())
	require.NoError(t, err)
	t.Chdir(work)
	for _, entry := range os.Environ() {
		key, _, _ := strings.Cut(entry, "=")
		upper := strings.ToUpper(key)
		if strings.HasPrefix(upper, "MISE_") || strings.HasPrefix(upper, "XDG_") ||
			strings.HasPrefix(upper, "VFOX_") || upper == "ASDF_DATA_DIR" || upper == "NVM_HOME" ||
			upper == "FNM_DIR" || upper == "SCOOP" {
			// Setenv registers restoration of the original value at cleanup.
			t.Setenv(key, "")
			require.NoError(t, os.Unsetenv(key))
		}
	}
	home := filepath.Join(work, "home")
	require.NoError(t, os.Mkdir(home, 0o755))
	local := filepath.Join(home, "AppData", "Local")
	t.Setenv("HOME", home)
	t.Setenv("USERPROFILE", home)
	t.Setenv("APPDATA", filepath.Join(home, "AppData", "Roaming"))
	t.Setenv("LOCALAPPDATA", local)
	t.Setenv("VFOX_HOME", filepath.Join(work, "vfox"))
	t.Setenv("MISE_TRUSTED_CONFIG_PATHS", work)
	t.Setenv("MISE_YES", "1")
	t.Setenv("NO_COLOR", "1")
	data = filepath.Join(home, ".local", "share", "mise")
	if runtime.GOOS == "windows" {
		data = filepath.Join(local, "mise")
	}
	t.Setenv("MISE_DATA_DIR", data)
	return repo, data
}

func run(t *testing.T, tool string, args ...string) string {
	t.Helper()
	cmd := exec.CommandContext(t.Context(), tool, args...)
	var stderr strings.Builder
	cmd.Stderr = &stderr
	out, err := cmd.Output()
	require.NoErrorf(t, err, "%s\n%s\n%s", cmd, out, stderr.String())
	return strings.TrimSpace(common.StripANSI(string(out)))
}

func install(t *testing.T, tool, version string) {
	t.Helper()
	spec := tool + "@" + version
	common.Retry(t.Context(), t, "mise use "+spec, func() (int, string) {
		cmd := exec.CommandContext(t.Context(), "mise", "use", spec)
		out, err := cmd.CombinedOutput()
		if err != nil {
			return cmd.ProcessState.ExitCode(), string(out) + "\n" + err.Error()
		}
		return 0, string(out)
	})
}

func checkNode(t *testing.T, root, version, tool string, args ...string) {
	t.Helper()
	require.Equal(t, "v"+version, run(t, tool, append(args, "node", "--version")...))
	// A matching preinstalled Node.js on PATH must not hide a broken link.
	actual := run(t, tool, append(args, "node", "-p", "process.execPath")...)
	want := filepath.Join(root, "bin", "node")
	if runtime.GOOS == "windows" {
		want = filepath.Join(root, "node.exe")
	}
	expected, err := os.Stat(want)
	require.NoError(t, err)
	got, err := os.Stat(actual)
	require.NoError(t, err)
	require.Truef(t, os.SameFile(expected, got), "node ran from %s, expected %s", actual, want)
}

func TestMiseUsesCheckout(t *testing.T) {
	repo, data := setup(t)
	const plugin = "vfox-nodejs-ci"
	const version = "24.11.0"
	run(t, "mise", "plugins", "link", "--force", plugin, repo)
	require.Equal(t, "vfox:"+plugin, run(t, "mise", "tool", plugin, "--backend"))
	install(t, plugin, version)
	root := filepath.Join(data, "installs", plugin, version)
	require.Equal(t, root, filepath.Clean(run(t, "mise", "where", plugin)))
	checkNode(t, root, version, "mise", "exec", "--")
}

// Detect keeps the first directory per release. Homebrew or Program Files
// can already contain one of the pinned releases on a hosted runner.
func unusedRelease(t *testing.T, inventory string) string {
	t.Helper()
	type release struct{ Version string }
	var installed []release
	require.NoError(t, json.Unmarshal([]byte(inventory), &installed))
	for _, candidate := range []string{"22.14.0", "22.13.1", "22.12.0"} {
		if !slices.Contains(installed, release{candidate}) {
			return candidate
		}
	}
	return ""
}

func TestUnusedRelease(t *testing.T) {
	require.Equal(t, "22.14.0", unusedRelease(t, "[]"))
	require.Equal(t, "22.13.1", unusedRelease(t, `[{"version":"22.14.0","path":"/node js"}]`))
	require.Empty(t, unusedRelease(t, `[{"version":"22.12.0"},{"version":"22.14.0"},{"version":"22.13.1"}]`))
}

func TestVfoxLinksMiseNode(t *testing.T) {
	repo, data := setup(t)
	archive := filepath.Join(t.TempDir(), "nodejs.zip")
	require.NoError(t, common.PackPlugin(repo, archive))
	run(t, "vfox", "add", "--source", archive, "nodejs")
	inventory := run(t, "vfox", "plugin", "run", "--offline", "--json", repo, "Detect")
	version := unusedRelease(t, inventory)
	require.NotEmpty(t, version, "cannot choose a free Node.js release from %s", inventory)

	require.Equal(t, "core:node", run(t, "mise", "tool", "node", "--backend"))
	install(t, "node", version)
	root := filepath.Join(data, "installs", "node", version)
	require.Equal(t, root, filepath.Clean(run(t, "mise", "where", "node")))
	links := run(t, "vfox", "link", "--detect", "nodejs", "-y")
	// Compare the actual link target, not its resolved path. The moving
	// aliases 22 and latest point to the same binary immediately after use.
	require.Contains(t, strings.Split(strings.ReplaceAll(links, "\r\n", "\n"), "\n"),
		"Linked nodejs@"+version+" -> "+root)
	checkNode(t, root, version, "vfox", "exec", "nodejs@"+version, "--")
}
