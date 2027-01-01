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

package common

import (
	"archive/zip"
	"os"
	"path/filepath"
	"testing"
)

func TestPackPlugin(t *testing.T) {
	repoRoot := t.TempDir()
	for name, content := range map[string]string{
		"metadata.lua":       "PLUGIN = {}",
		"hooks/env_keys.lua": "return {}",
		"lib/util.lua":       "return {}",
	} {
		path := filepath.Join(repoRoot, filepath.FromSlash(name))
		if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(path, []byte(content), 0o600); err != nil {
			t.Fatal(err)
		}
	}

	zipPath := filepath.Join(t.TempDir(), "nodejs.zip")
	if err := PackPlugin(repoRoot, zipPath); err != nil {
		t.Fatalf("PackPlugin: %v", err)
	}

	archive, err := zip.OpenReader(zipPath)
	if err != nil {
		t.Fatal(err)
	}
	defer archive.Close()
	got := make(map[string]bool, len(archive.File))
	for _, file := range archive.File {
		got[file.Name] = true
	}
	for _, want := range []string{"metadata.lua", "hooks/env_keys.lua", "lib/util.lua"} {
		if !got[want] {
			t.Errorf("plugin archive missing %q", want)
		}
	}
}
