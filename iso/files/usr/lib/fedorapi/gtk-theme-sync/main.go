// gtk-theme-sync syncs the GTK theme and GNOME accent with Zed,
// Ghostty and Flatpak.
//
// Go port of gtk_theme_sync.py, with behavior parity
// (same messages, same rewrite logic, same Flatpak theme signing
// algorithm).
//
// Reads color-scheme and accent-color from org.gnome.desktop.interface and:
//   - rewrites the Zed theme accent keys (zedwaita.json)
//   - rewrites the `background` key of the Ghostty themes
//   - sets gtk-theme (adw-gtk3/adw-gtk3-dark) and GTK3/4 settings.ini
//   - copies GTK3 themes to ~/.local/share/themes (Flatpak)
//   - syncs the icon-theme with the Adwaita-<accent> variant
//     (auto adwaita colors + MoreWaita)
//
// The tint is always recalculated from fixed neutral bases, never from the
// value already written, so the binary is idempotent: run it a thousand
// times and get the same result; changing color does not accumulate hue.
//
// Usage:
//
//	gtk-theme-sync            rewrites the files
//	gtk-theme-sync --dry-run  only shows what would change
//	gtk-theme-sync --monitor  daemon: reapplies when keys change
package main

import (
	"bufio"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"time"
)

var home = mustHome()

func mustHome() string {
	h, err := os.UserHomeDir()
	if err != nil || h == "" {
		h = os.Getenv("HOME")
	}
	return h
}

var (
	zedTheme      = filepath.Join(home, ".config/zed/themes/zedwaita.json")
	ghosttyThemes = filepath.Join(home, ".config/ghostty/themes")
)

// accents maps the GNOME accent to (accent_bg_color, lightened variant
// for dark text). The first is the base color, used by Nautilus and other
// GTK apps; the second is what libadwaita uses for text on dark background.
var accents = map[string][2]string{
	"blue":   {"#3584e4", "#81d0ff"},
	"teal":   {"#2190a4", "#7bdff4"},
	"green":  {"#3a944a", "#8de698"},
	"yellow": {"#c88800", "#ffc057"},
	"orange": {"#ed5b00", "#ff9c5b"},
	"red":    {"#e62d42", "#ff888c"},
	"pink":   {"#d56199", "#ffa0d8"},
	"purple": {"#9141ac", "#fba7ff"},
	"brown":  {"#a5734b", "#d5b69a"},
	"slate":  {"#6f8396", "#bbd1e5"},
}

// zedPlain: chaves de accent puro.
var zedPlain = []string{
	"text.accent", "icon.accent", "link_text.hover",
	"border.focused", "border.selected",
	"pane.focused_border", "panel.focused_border",
	"info", "renamed",
}

// zedAlpha: chaves de accent com alpha fixo.
var zedAlpha = map[string]string{
	"info.background":                           "1a",
	"info.border":                               "15",
	"renamed.background":                        "1a",
	"renamed.border":                            "15",
	"hint.border":                               "15",
	"drop_target.background":                    "80",
	"search.match_background":                   "40",
	"version_control.conflict_marker.theirs":    "1a",
	"editor.document_highlight.read_background": "15",
}

// zedSelection: selection states. Uses the accent BASE (like Nautilus),
// not the text variant: with the text variant the selection turns a
// purple-gray unrelated to the rest of the desktop. 35% on active, 22%
// on selected (to keep hierarchy).
var zedSelection = map[string]string{
	"element.active":         "59",
	"element.selected":       "38",
	"ghost_element.active":   "59",
	"ghost_element.selected": "38",
}

// zedSurfaces: surfaces, without tint. Bases measured in Nautilus with the
// system's real CSS (accent slate, without ChromaLeon): sidebar #2e2e32,
// content area #1d1d20, chrome #222226. They are exactly the colors the
// Adwaita palette defines (sidebar_bg_color, view_bg_color and
// window_bg_color), so Zed ends up with the same tone as the system's GTK4
// apps instead of lighter.
//
// No tint on purpose: adw-gtk3-colorizer only touches the accent, and an
// accent tint over a dark surface lightens everything, leaving Zed ~5
// points above the other apps.
var zedSurfaces = []struct {
	key         string
	dark, light string
}{
	// chrome / fundo da janela
	{"background", "#222226", "#fafafa"},
	{"tab_bar.background", "#222226", "#fafafa"},
	{"tab.inactive_background", "#222226", "#fafafa"},
	{"title_bar.background", "#222226", "#ffffff"},
	{"title_bar.inactive_background", "#222226", "#ebebeb"},
	{"terminal.background", "#222226", "#fcfcfc"},
	// mid level: sidebar, panels and elevated surfaces
	{"surface.background", "#2e2e32", "#ffffff"},
	{"elevated_surface.background", "#2e2e32", "#ffffff"},
	{"panel.background", "#2e2e32", "#ebebeb"},
	{"toolbar.background", "#2e2e32", "#ffffff"},
	{"status_bar.background", "#2e2e32", "#ebebeb"},
	{"tab.active_background", "#2e2e32", "#ffffff"},
	{"editor.subheader.background", "#2e2e32", "#ebebeb"},
	{"editor.active_line.background", "#2e2e32", "#f6f5f4"},
	// darker level: the editor
	{"editor.background", "#1d1d20", "#fcfcfc"},
	{"editor.gutter.background", "#1d1d20", "#fcfcfc"},
}

// ghosttyBackground: background base and tint intensity per
// appearance. Cursor and text selection stay neutral on purpose (like in
// Zed): the accent should not color the user's content.
var ghosttyBackground = []struct {
	appearance string
	base       string
	ratio      float64
}{
	{"dark", "#1d1d20", 0.05},
	{"light", "#ffffff", 0.07},
}

// gsettings reads a dconf key and returns the value without quotes.
func gsettings(key string) string {
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	out, err := exec.CommandContext(ctx, "gsettings", "get", "org.gnome.desktop.interface", key).Output()
	if err != nil {
		return ""
	}
	s := strings.TrimSpace(string(out))
	if len(s) >= 2 && s[0] == '\'' && s[len(s)-1] == '\'' {
		s = s[1 : len(s)-1]
	}
	return s
}

// gsettingsSet writes a dconf key; returns true on success.
func gsettingsSet(key, value string) bool {
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, "gsettings", "set", "org.gnome.desktop.interface", key, value)
	if err := cmd.Run(); err != nil {
		fmt.Fprintf(os.Stderr, "gsettings: failed to write %s: %v\n", key, err)
		return false
	}
	return true
}

var hex6Re = regexp.MustCompile(`^#[0-9a-fA-F]{6}$`)

// mixHex mixes accent over base at the given ratio (0-1).
func mixHex(base, accent string, ratio float64) string {
	parse := func(value string) ([]int, bool) {
		h := strings.TrimPrefix(value, "#")
		if len(h) == 3 {
			h = string([]byte{h[0], h[0], h[1], h[1], h[2], h[2]})
		}
		if len(h) > 6 {
			h = h[:6]
		}
		if len(h) != 6 {
			return nil, false
		}
		nums := make([]int, 3)
		for i := 0; i < 3; i++ {
			n, err := strconv.ParseUint(h[i*2:i*2+2], 16, 32)
			if err != nil {
				return nil, false
			}
			nums[i] = int(n)
		}
		return nums, true
	}
	b, okB := parse(base)
	a, okA := parse(accent)
	if !okB || !okA {
		return base
	}
	var sb strings.Builder
	sb.WriteString("#")
	for i := 0; i < 3; i++ {
		v := math.Round(float64(b[i]) + (float64(a[i])-float64(b[i]))*ratio)
		fmt.Fprintf(&sb, "%02x", int(v))
	}
	return sb.String()
}

// resolveAccent returns (base, text) of the current accent, or false if not
// recognizable.
func resolveAccent() ([2]string, bool) {
	name := gsettings("accent-color")
	if pair, ok := accents[name]; ok {
		return pair, true
	}
	// GNOME 47+ accepts hex directly; in that case base and text are the same color
	if hex6Re.MatchString(name) {
		return [2]string{name, name}, true
	}
	return [2]string{}, false
}

func escapeKey(key string) string {
	return strings.ReplaceAll(key, ".", `\.`)
}

// rewrite replaces the value of key in all occurrences.
//
// alpha fixes the transparency suffix. first allows using different colors
// on the 1st occurrence (dark theme) and the following ones (light theme).
func rewrite(content, key string, alpha *string, first func(n int) string) (string, int) {
	suffix := ""
	if alpha != nil {
		suffix = `([0-9a-fA-F]{2})?`
	}
	pattern := regexp.MustCompile(`"` + escapeKey(key) + `":\s*"#[0-9a-fA-F]{6}` + suffix + `"`)
	count := 0
	out := pattern.ReplaceAllStringFunc(content, func(match string) string {
		count++
		// prefix = everything up to the `#` (the key and value opening); the
		// old hex is discarded and replaced by the new color
		prefix := match[:strings.Index(match, "#")]
		alphaOut := ""
		if alpha != nil {
			alphaOut = *alpha
		}
		return prefix + first(count) + alphaOut + `"`
	})
	return out, count
}

func syncZed(baseHex, textHex string, dryRun bool) {
	if _, err := os.Stat(zedTheme); err != nil {
		fmt.Printf("zed: %s does not exist, skipping\n", zedTheme)
		return
	}
	raw, err := os.ReadFile(zedTheme)
	if err != nil {
		fmt.Printf("zed: failed to read %s: %v\n", zedTheme, err)
		return
	}
	content := string(raw)
	original := content

	// pure accent: dark uses the text variant, light uses the base
	textFirst := func(n int) string {
		if n == 1 {
			return textHex
		}
		return baseHex
	}
	for _, key := range zedPlain {
		content, _ = rewrite(content, key, nil, textFirst)
	}
	// accent with alpha: same color rule, fixed alpha
	// (the keys above use the text variant on the dark theme, because there
	// the accent needs contrast over a dark background)
	for key, alpha := range zedAlpha {
		a := alpha
		content, _ = rewrite(content, key, &a, textFirst)
	}
	// selection states: always the accent base
	baseFirst := func(int) string { return baseHex }
	for key, alpha := range zedSelection {
		a := alpha
		content, _ = rewrite(content, key, &a, baseFirst)
	}
	// surfaces: pure base, without tint (to match the system's GTK4 apps)
	for _, s := range zedSurfaces {
		content = rewriteSurface(content, s)
	}

	if content == original {
		fmt.Println("zed: already up to date")
		return
	}
	if dryRun {
		fmt.Println("zed: (dry-run) would change")
		return
	}
	if err := os.WriteFile(zedTheme, []byte(content), 0o644); err != nil {
		fmt.Printf("zed: failed to write %s: %v\n", zedTheme, err)
		return
	}
	fmt.Printf("zed: theme updated (accent base %s, text %s)\n", baseHex, textHex)
}

// rewriteSurface rewrites a surface key with fixed colors
// (1st occurrence = dark, the rest = light), discarding the alpha.
func rewriteSurface(content string, s struct{ key, dark, light string }) string {
	pattern := regexp.MustCompile(`"` + escapeKey(s.key) + `":\s*"#[0-9a-fA-F]{6}([0-9a-fA-F]{2})?"`)
	count := 0
	return pattern.ReplaceAllStringFunc(content, func(match string) string {
		count++
		color := s.dark
		if count > 1 {
			color = s.light
		}
		return match[:strings.Index(match, "#")] + color + `"`
	})
}

func syncGhostty(baseHex string, dryRun bool) {
	for _, g := range ghosttyBackground {
		path := filepath.Join(ghosttyThemes, "gtk-theme-sync-"+g.appearance)
		if _, err := os.Stat(path); err != nil {
			fmt.Printf("ghostty: %s does not exist, skipping\n", path)
			continue
		}
		raw, err := os.ReadFile(path)
		if err != nil {
			fmt.Printf("ghostty: failed to read %s: %v\n", path, err)
			continue
		}
		content := string(raw)
		tinted := mixHex(g.base, baseHex, g.ratio)
		updated := regexp.MustCompile(`(?m)^background = #[0-9a-fA-F]{6}$`).ReplaceAllString(content, "background = "+tinted)
		if updated == content {
			fmt.Printf("ghostty/%s: already up to date\n", g.appearance)
			continue
		}
		if dryRun {
			fmt.Printf("ghostty/%s: (dry-run) would change\n", g.appearance)
			continue
		}
		if err := os.WriteFile(path, []byte(updated), 0o644); err != nil {
			fmt.Printf("ghostty: failed to write %s: %v\n", path, err)
			continue
		}
		fmt.Printf("ghostty/%s: background -> %s\n", g.appearance, tinted)
	}
}

// syncFlatpakThemes copies the system GTK3 themes to
// ~/.local/share/themes.
//
// Flatpak apps cannot see /usr/share/themes (Flatpak mounts the host at
// /run/host, outside the app's XDG_DATA_DIRS) and a symlink does not help
// either, because the target ends up outside the sandbox. The only way that
// works is to have a real copy inside a granted directory.
//
// Recopies only when the source theme's signature changes, i.e. when the
// system package is updated.
func syncFlatpakThemes() {
	srcRoot := "/usr/share/themes"
	dstRoot := filepath.Join(home, ".local/share/themes")
	stampFile := filepath.Join(home, ".cache/gtk-theme-sync/themes.stamp")
	themes := []string{"adw-gtk3", "adw-gtk3-dark"}

	signatures := map[string]string{}
	for _, name := range themes {
		source := filepath.Join(srcRoot, name)
		info, err := os.Stat(source)
		if err != nil || !info.IsDir() {
			fmt.Printf("flatpak: %s missing, skipping\n", source)
			return
		}
		digest := sha256.New()
		filepath.WalkDir(source, func(path string, d os.DirEntry, err error) error {
			if err != nil || d.IsDir() {
				return nil
			}
			rel, relErr := filepath.Rel(source, path)
			if relErr != nil {
				return nil
			}
			info, infoErr := d.Info()
			if infoErr != nil {
				return nil
			}
			digest.Write([]byte(rel))
			digest.Write([]byte(strconv.FormatInt(info.Size(), 10)))
			return nil
		})
		signatures[name] = hex.EncodeToString(digest.Sum(nil))
	}

	previous := map[string]string{}
	if raw, err := os.ReadFile(stampFile); err == nil {
		for _, line := range strings.Split(string(raw), "\n") {
			if k, v, ok := strings.Cut(line, "="); ok {
				previous[k] = v
			}
		}
	}

	if mapsEqual(previous, signatures) {
		return
	}

	for _, name := range themes {
		destination := filepath.Join(dstRoot, name)
		temporary := filepath.Join(dstRoot, "."+name+".tmp")
		os.RemoveAll(temporary)
		if err := copyTree(filepath.Join(srcRoot, name), temporary); err != nil {
			fmt.Printf("flatpak: failed to copy %s: %v\n", name, err)
			continue
		}
		os.RemoveAll(destination)
		if err := os.Rename(temporary, destination); err != nil {
			fmt.Printf("flatpak: failed to move %s: %v\n", name, err)
		}
	}

	if err := os.MkdirAll(filepath.Dir(stampFile), 0o755); err != nil {
		fmt.Printf("flatpak: failed to create stamp dir: %v\n", err)
		return
	}
	var sb strings.Builder
	for _, name := range []string{"adw-gtk3", "adw-gtk3-dark"} {
		fmt.Fprintf(&sb, "%s=%s\n", name, signatures[name])
	}
	if err := os.WriteFile(stampFile, []byte(sb.String()), 0o644); err != nil {
		fmt.Printf("flatpak: failed to write stamp: %v\n", err)
		return
	}
	fmt.Println("flatpak: GTK3 themes copied to ~/.local/share/themes")
}

func mapsEqual(a, b map[string]string) bool {
	if len(a) != len(b) {
		return false
	}
	for k, v := range a {
		if b[k] != v {
			return false
		}
	}
	return true
}

// copyTree copies src to dst (dst does not need to exist). Symlinks are
// recreated as symlinks.
func copyTree(src, dst string) error {
	return filepath.WalkDir(src, func(path string, d os.DirEntry, err error) error {
		if err != nil {
			return err
		}
		rel, relErr := filepath.Rel(src, path)
		if relErr != nil {
			return relErr
		}
		target := filepath.Join(dst, rel)
		switch {
		case d.IsDir():
			return os.MkdirAll(target, 0o755)
		case d.Type()&os.ModeSymlink != 0:
			link, linkErr := os.Readlink(path)
			if linkErr != nil {
				return linkErr
			}
			os.Remove(target)
			return os.Symlink(link, target)
		default:
			return copyFile(path, target)
		}
	})
}

func copyFile(src, dst string) error {
	in, err := os.Open(src)
	if err != nil {
		return err
	}
	defer in.Close()
	info, err := in.Stat()
	if err != nil {
		return err
	}
	out, err := os.OpenFile(dst, os.O_WRONLY|os.O_CREATE|os.O_TRUNC, info.Mode().Perm())
	if err != nil {
		return err
	}
	if _, err := io.Copy(out, in); err != nil {
		out.Close()
		return err
	}
	return out.Close()
}

// gtkThemeForScheme mapeia o color-scheme do GNOME para o tema GTK3 legado
// correspondente.
func gtkThemeForScheme(scheme string) string {
	if strings.Contains(scheme, "dark") {
		return "adw-gtk3-dark"
	}
	return "adw-gtk3"
}

// iconThemeForAccent mapeia o accent do GNOME para a variante
// Adwaita-<cor> (adwaita-colors + MoreWaita).
func iconThemeForAccent(name string) (string, bool) {
	if name == "" {
		return "", false
	}
	for _, r := range name {
		if r < 'a' || r > 'z' {
			return "", false
		}
	}
	candidate := "Adwaita-" + name
	for _, base := range []string{
		filepath.Join(home, ".local/share/icons"),
		"/usr/share/icons",
	} {
		if _, err := os.Stat(filepath.Join(base, candidate, "index.theme")); err == nil {
			return candidate, true
		}
	}
	return "", false
}

// syncIconTheme syncs the icon-theme with the Adwaita-<accent> variant
// (auto adwaita colors).
func syncIconTheme(accentName string, dryRun bool) bool {
	target, ok := iconThemeForAccent(accentName)
	if !ok {
		fmt.Printf("icon-theme: Adwaita-%s variant missing, skipping\n", accentName)
		return false
	}
	current := gsettings("icon-theme")
	if current == target {
		fmt.Printf("icon-theme: already at '%s'\n", target)
		return false
	}
	if dryRun {
		fmt.Printf("icon-theme: (dry-run) '%s' -> '%s'\n", current, target)
		return true
	}
	if gsettingsSet("icon-theme", target) {
		fmt.Printf("icon-theme: '%s' -> '%s'\n", current, target)
		return true
	}
	fmt.Printf("icon-theme: could not write (current '%s')\n", current)
	return false
}

// updateSettingsIni garante gtk-theme-name e
// gtk-application-prefer-dark-theme no settings.ini.
func updateSettingsIni(path, theme string, preferDark bool) (bool, error) {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return false, err
	}
	var lines []string
	if raw, err := os.ReadFile(path); err == nil {
		lines = strings.Split(strings.TrimSuffix(string(raw), "\n"), "\n")
	}
	// locates or creates the [Settings] section
	sectionIndex := -1
	for i, line := range lines {
		if strings.EqualFold(strings.TrimSpace(line), "[settings]") {
			sectionIndex = i
			break
		}
	}
	if sectionIndex < 0 {
		if len(lines) > 0 && strings.TrimSpace(lines[len(lines)-1]) != "" {
			lines = append(lines, "")
		}
		lines = append(lines, "[Settings]")
		sectionIndex = len(lines) - 1
	}

	// collects existing keys in the section (until the next section or end)
	end := len(lines)
	for j := sectionIndex + 1; j < len(lines); j++ {
		trimmed := strings.TrimSpace(lines[j])
		if strings.HasPrefix(trimmed, "[") && strings.HasSuffix(trimmed, "]") {
			end = j
			break
		}
	}

	darkValue := "0"
	if preferDark {
		darkValue = "1"
	}
	wanted := map[string]string{
		"gtk-theme-name":                    theme,
		"gtk-application-prefer-dark-theme": darkValue,
	}
	present := map[string]bool{}
	for j := sectionIndex + 1; j < end; j++ {
		if k, _, ok := strings.Cut(lines[j], "="); ok {
			key := strings.TrimSpace(k)
			if _, isWanted := wanted[key]; isWanted {
				lines[j] = key + " = " + wanted[key]
				present[key] = true
			}
		}
	}

	// inserts the missing ones right after the section header
	insertAt := sectionIndex + 1
	for _, key := range []string{"gtk-theme-name", "gtk-application-prefer-dark-theme"} {
		if !present[key] {
			newLines := make([]string, 0, len(lines)+1)
			newLines = append(newLines, lines[:insertAt]...)
			newLines = append(newLines, key+" = "+wanted[key])
			newLines = append(newLines, lines[insertAt:]...)
			lines = newLines
			insertAt++
			end++
		}
	}

	newContent := strings.Join(lines, "\n") + "\n"
	if raw, err := os.ReadFile(path); err == nil && string(raw) == newContent {
		return false, nil
	}
	if err := os.WriteFile(path, []byte(newContent), 0o644); err != nil {
		return false, err
	}
	return true, nil
}

// syncGtkTheme syncs gtk-theme (legacy apps) with the GNOME color-scheme.
//
// GNOME 50 no longer has Adwaita-dark in /usr/share/themes, so an old
// gtk-theme 'Adwaita-dark' value falls back to HighContrast. Here we force
// the adw-gtk3/adw-gtk3-dark pair, which is what gtk-theme-sync copies to
// Flatpak, and keep the GTK3/GTK4 settings.ini up to date (GNOME 50 bug
// where GTK4 ignores prefer-dark via gsettings).
func syncGtkTheme(dryRun bool) bool {
	scheme := gsettings("color-scheme")
	target := gtkThemeForScheme(scheme)
	dark := strings.Contains(scheme, "dark")
	current := gsettings("gtk-theme")

	changed := false
	if current != target {
		if dryRun {
			fmt.Printf("gtk-theme: (dry-run) '%s' -> '%s'\n", current, target)
		} else {
			if gsettingsSet("gtk-theme", target) {
				fmt.Printf("gtk-theme: '%s' -> '%s'\n", current, target)
				changed = true
			} else {
				fmt.Printf("gtk-theme: could not write (current '%s')\n", current)
			}
		}
	} else {
		fmt.Printf("gtk-theme: already at '%s'\n", target)
	}

	darkValue := "0"
	if dark {
		darkValue = "1"
	}
	desired := "[Settings]\ngtk-theme-name = " + target + "\ngtk-application-prefer-dark-theme = " + darkValue + "\n"
	for _, path := range []string{
		filepath.Join(home, ".config/gtk-3.0/settings.ini"),
		filepath.Join(home, ".config/gtk-4.0/settings.ini"),
	} {
		if dryRun {
			currentContent := ""
			if raw, err := os.ReadFile(path); err == nil {
				currentContent = string(raw)
			}
			if currentContent == desired {
				fmt.Printf("settings.ini: %s already up to date\n", path)
			} else {
				fmt.Printf("settings.ini: (dry-run) atualizaria %s\n", path)
			}
			continue
		}
		updated, err := updateSettingsIni(path, target, dark)
		if err != nil {
			fmt.Printf("settings.ini: failure in %s: %v\n", path, err)
			continue
		}
		if updated {
			fmt.Printf("settings.ini: %s updated\n", path)
			changed = true
		} else {
			fmt.Printf("settings.ini: %s already up to date\n", path)
		}
	}
	return changed
}

func runOnce(dryRun bool) int {
	accentName := gsettings("accent-color")
	pair, ok := resolveAccent()
	if !ok {
		name := accentName
		if name == "" {
			name = "?"
		}
		fmt.Fprintf(os.Stderr, "accent '%s' not recognized; nothing changed\n", name)
		return 1
	}
	baseHex, textHex := pair[0], pair[1]
	if dryRun {
		fmt.Printf("-- dry-run: accent base %s, texto %s --\n", baseHex, textHex)
	}
	syncZed(baseHex, textHex, dryRun)
	syncGhostty(baseHex, dryRun)
	syncGtkTheme(dryRun)
	syncIconTheme(accentName, dryRun)
	if !dryRun {
		syncFlatpakThemes()
	}
	return 0
}

type monitorEvent struct {
	key  string
	line string
	dead bool
}

// monitor is the daemon: reapplies the theme/accent whenever a relevant
// key changes.
//
// GNOME 50 redefines gtk-theme independently of color-scheme (and
// sometimes without changing the accent), so monitoring only those two
// keys leaves the wrong theme stuck on screen. The dconf mtime trigger is
// also unreliable; here we use `gsettings monitor` for each key the sync
// writes.
func monitor() int {
	runOnce(false)

	events := make(chan monitorEvent, 16)
	streams := 0
	for _, key := range []string{"color-scheme", "accent-color", "gtk-theme"} {
		cmd := exec.Command("gsettings", "monitor", "org.gnome.desktop.interface", key)
		stdout, err := cmd.StdoutPipe()
		if err != nil {
			fmt.Fprintf(os.Stderr, "monitor: failed to monitor %s: %v\n", key, err)
			continue
		}
		if err := cmd.Start(); err != nil {
			fmt.Fprintf(os.Stderr, "monitor: failed to monitor %s: %v\n", key, err)
			continue
		}
		streams++
		go func(key string, r io.Reader) {
			scanner := bufio.NewScanner(r)
			for scanner.Scan() {
				events <- monitorEvent{key: key, line: scanner.Text()}
			}
			// monitor morreu; o Restart=on-failure da unit reinicia o daemon
			events <- monitorEvent{key: key, dead: true}
		}(key, stdout)
	}

	if streams == 0 {
		fmt.Fprintln(os.Stderr, "monitor: no key monitored")
		return 1
	}

	for ev := range events {
		if ev.dead {
			return 1
		}
		fmt.Printf("monitor: %s changed (%s)\n", ev.key, ev.line)
		runOnce(false)
	}
	return 0
}

func main() {
	args := os.Args[1:]
	for _, a := range args {
		if a == "--monitor" {
			os.Exit(monitor())
		}
	}
	dryRun := false
	for _, a := range args {
		if a == "--dry-run" {
			dryRun = true
		}
	}
	os.Exit(runOnce(dryRun))
}
