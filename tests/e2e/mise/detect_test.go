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

package mise

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/version-fox/vfox-nodejs/tests/e2e/common"
)

// Exercise the host's directory listing and version probe with a real binary.
// A separate copy lets checkNode catch a fallback to the node on PATH.
func TestVfoxLinksManagerLayouts(t *testing.T) {
	if testing.Short() {
		t.Skip("skip host Node.js checks in short mode")
	}
	version := strings.TrimPrefix(run(t, "node", "--version"), "v")
	source := run(t, "node", "-p", "process.execPath")
	node, err := os.ReadFile(source)
	require.NoError(t, err)

	apps := []string{"fnm"}
	if runtime.GOOS == "windows" {
		apps = append(apps, "nodejs", "nodejs-lts")
	}
	for _, app := range apps {
		t.Run(app, func(t *testing.T) {
			repo, _ := setup(t)
			home := os.Getenv("HOME")
			fnm := filepath.Join(home, "fast node")
			scoop := filepath.Join(home, "scoop")
			t.Setenv("FNM_DIR", fnm)
			t.Setenv("SCOOP", scoop)
			root := filepath.Join(fnm, "node-versions", "v"+version, "installation")
			if app != "fnm" {
				root = filepath.Join(scoop, "apps", app, version)
			}
			binary := filepath.Join(root, "bin", "node")
			if runtime.GOOS == "windows" {
				binary = filepath.Join(root, "node.exe")
			}
			require.NoError(t, os.MkdirAll(filepath.Dir(binary), 0o755))
			require.NoError(t, os.WriteFile(binary, node, 0o755))
			if runtime.GOOS == "darwin" {
				// The runner's node loads libnode via @executable_path/../lib.
				lib := filepath.Join(filepath.Dir(source), "..", "lib")
				require.NoError(t, os.Symlink(lib, filepath.Join(root, "lib")))
			}

			archive := filepath.Join(t.TempDir(), "nodejs.zip")
			require.NoError(t, common.PackPlugin(repo, archive))
			run(t, "vfox", "add", "--source", archive, "nodejs")
			links := run(t, "vfox", "link", "--detect", "nodejs", "-y")
			require.Contains(t, strings.Split(strings.ReplaceAll(links, "\r\n", "\n"), "\n"),
				"Linked nodejs@"+version+" -> "+root)
			checkNode(t, root, version, "vfox", "exec", "nodejs@"+version, "--")
		})
	}
}
