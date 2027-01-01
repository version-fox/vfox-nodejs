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
	"io"
	"os"
	"path/filepath"
)

// PackPlugin zips metadata.lua, hooks and lib from repoRoot into zipPath.
func PackPlugin(repoRoot, zipPath string) error {
	entries := []string{filepath.Join(repoRoot, "metadata.lua")}
	for _, dir := range []string{"hooks", "lib"} {
		found, err := filepath.Glob(filepath.Join(repoRoot, dir, "*"))
		if err != nil {
			return err
		}
		entries = append(entries, found...)
	}
	out, err := os.Create(zipPath)
	if err != nil {
		return err
	}
	defer out.Close()
	w := zip.NewWriter(out)
	defer w.Close()
	for _, abs := range entries {
		info, err := os.Stat(abs)
		if err != nil {
			return err
		}
		if info.IsDir() {
			continue
		}
		rel, err := filepath.Rel(repoRoot, abs)
		if err != nil {
			return err
		}
		name := filepath.ToSlash(rel)
		fw, err := w.Create(name)
		if err != nil {
			return err
		}
		fr, err := os.Open(abs)
		if err != nil {
			return err
		}
		if _, err := io.Copy(fw, fr); err != nil {
			_ = fr.Close()
			return err
		}
		if err := fr.Close(); err != nil {
			return err
		}
	}
	return nil
}
