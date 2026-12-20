// gtk-theme-sync sincroniza o tema GTK e o accent do GNOME com Zed,
// Ghostty e Flatpak.
//
// Port em Go do gtk_theme_sync.py, com paridade de comportamento
// (mesmas mensagens, mesma lógica de reescrita, mesmo algoritmo de
// assinatura dos temas Flatpak).
//
// Lê o color-scheme e o accent-color em org.gnome.desktop.interface e:
//   - regrava as chaves de accent do tema do Zed (zedwaita.json)
//   - regrava a chave `background` dos temas do Ghostty
//   - define gtk-theme (adw-gtk3/adw-gtk3-dark) e settings.ini GTK3/4
//   - copia temas GTK3 para ~/.local/share/themes (Flatpak)
//   - sincroniza o icon-theme com a variante Adwaita-<accent>
//     (auto adwaita colors + MoreWaita)
//
// O tint é sempre recalculado a partir de bases neutras fixas, nunca do
// valor já gravado, então o binário é idempotente: rodar mil vezes dá o
// mesmo resultado e trocar de cor não acumula tom.
//
// Uso:
//
//	gtk-theme-sync            regrava os arquivos
//	gtk-theme-sync --dry-run  só mostra o que mudaria
//	gtk-theme-sync --monitor  daemon: reaplica quando as chaves mudam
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

// accents mapeia o accent do GNOME para (accent_bg_color, variante
// clareada para texto em dark). A primeira é a cor base, a que o Nautilus
// e os demais apps GTK usam; a segunda é o que o libadwaita usa para
// texto sobre fundo escuro.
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

// zedSelection: estados de seleção. Usa o accent BASE (como o Nautilus),
// não a variante de texto: com a variante de texto a seleção fica num
// cinza-arroxeado sem relação com o resto do desktop. 35% no active, 22%
// no selected (para manter hierarquia).
var zedSelection = map[string]string{
	"element.active":         "59",
	"element.selected":       "38",
	"ghost_element.active":   "59",
	"ghost_element.selected": "38",
}

// zedSurfaces: superfícies, sem tint. Bases medidas no Nautilus com o CSS
// real do sistema (accent slate, sem ChromaLeon): sidebar #2e2e32, área de
// conteúdo #1d1d20, chrome #222226. São exatamente as cores que a paleta
// Adwaita define (sidebar_bg_color, view_bg_color e window_bg_color), então
// o Zed fica com o mesmo tom dos apps GTK4 do sistema em vez de mais claro.
//
// Sem tint de propósito: o adw-gtk3-colorizer mexe só no accent, e um tint
// de accent sobre superfície escura clareia tudo, deixando o Zed ~5 pontos
// acima dos demais apps.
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
	// meio nível: sidebar, painéis e superfícies elevadas
	{"surface.background", "#2e2e32", "#ffffff"},
	{"elevated_surface.background", "#2e2e32", "#ffffff"},
	{"panel.background", "#2e2e32", "#ebebeb"},
	{"toolbar.background", "#2e2e32", "#ffffff"},
	{"status_bar.background", "#2e2e32", "#ebebeb"},
	{"tab.active_background", "#2e2e32", "#ffffff"},
	{"editor.subheader.background", "#2e2e32", "#ebebeb"},
	{"editor.active_line.background", "#2e2e32", "#f6f5f4"},
	// nível mais escuro: o editor
	{"editor.background", "#1d1d20", "#fcfcfc"},
	{"editor.gutter.background", "#1d1d20", "#fcfcfc"},
}

// ghosttyBackground: base do background e intensidade do tint por
// aparência. Cursor e seleção de texto ficam neutros de propósito (como no
// Zed): o accent não deve colorir o conteúdo do usuário.
var ghosttyBackground = []struct {
	appearance string
	base       string
	ratio      float64
}{
	{"dark", "#1d1d20", 0.05},
	{"light", "#ffffff", 0.07},
}

// gsettings lê uma chave do dconf e devolve o valor sem aspas.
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

// gsettingsSet grava uma chave do dconf; devolve true em sucesso.
func gsettingsSet(key, value string) bool {
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, "gsettings", "set", "org.gnome.desktop.interface", key, value)
	if err := cmd.Run(); err != nil {
		fmt.Fprintf(os.Stderr, "gsettings: falha ao gravar %s: %v\n", key, err)
		return false
	}
	return true
}

var hex6Re = regexp.MustCompile(`^#[0-9a-fA-F]{6}$`)

// mixHex mistura accent sobre base na proporção ratio (0-1).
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

// resolveAccent devolve (base, texto) do accent atual, ou false se não
// reconhecível.
func resolveAccent() ([2]string, bool) {
	name := gsettings("accent-color")
	if pair, ok := accents[name]; ok {
		return pair, true
	}
	// GNOME 47+ aceita hex direto; nesse caso base e texto são a mesma cor
	if hex6Re.MatchString(name) {
		return [2]string{name, name}, true
	}
	return [2]string{}, false
}

func escapeKey(key string) string {
	return strings.ReplaceAll(key, ".", `\.`)
}

// rewrite substitui o valor de key em todas as ocorrências.
//
// alpha fixa o sufixo de transparência. first permite usar cores diferentes
// na 1ª ocorrência (tema dark) e nas seguintes (tema light).
func rewrite(content, key string, alpha *string, first func(n int) string) (string, int) {
	suffix := ""
	if alpha != nil {
		suffix = `([0-9a-fA-F]{2})?`
	}
	pattern := regexp.MustCompile(`"` + escapeKey(key) + `":\s*"#[0-9a-fA-F]{6}` + suffix + `"`)
	count := 0
	out := pattern.ReplaceAllStringFunc(content, func(match string) string {
		count++
		// prefixo = tudo até o `#` (a chave e a abertura do valor); o hex
		// antigo é descartado e substituído pela cor nova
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
		fmt.Printf("zed: %s não existe, pulando\n", zedTheme)
		return
	}
	raw, err := os.ReadFile(zedTheme)
	if err != nil {
		fmt.Printf("zed: falha ao ler %s: %v\n", zedTheme, err)
		return
	}
	content := string(raw)
	original := content

	// accent puro: dark usa a variante de texto, light usa a base
	textFirst := func(n int) string {
		if n == 1 {
			return textHex
		}
		return baseHex
	}
	for _, key := range zedPlain {
		content, _ = rewrite(content, key, nil, textFirst)
	}
	// accent com alpha: mesma regra de cor, alpha fixo
	// (as chaves acima usam a variante de texto no tema dark, porque ali o
	// accent precisa de contraste sobre fundo escuro)
	for key, alpha := range zedAlpha {
		a := alpha
		content, _ = rewrite(content, key, &a, textFirst)
	}
	// estados de seleção: sempre o accent base
	baseFirst := func(int) string { return baseHex }
	for key, alpha := range zedSelection {
		a := alpha
		content, _ = rewrite(content, key, &a, baseFirst)
	}
	// superfícies: base pura, sem tint (para casar com os apps GTK4 do sistema)
	for _, s := range zedSurfaces {
		content = rewriteSurface(content, s)
	}

	if content == original {
		fmt.Println("zed: já estava em dia")
		return
	}
	if dryRun {
		fmt.Println("zed: (dry-run) mudaria")
		return
	}
	if err := os.WriteFile(zedTheme, []byte(content), 0o644); err != nil {
		fmt.Printf("zed: falha ao gravar %s: %v\n", zedTheme, err)
		return
	}
	fmt.Printf("zed: tema atualizado (accent base %s, texto %s)\n", baseHex, textHex)
}

// rewriteSurface reescreve uma chave de superfície com cores fixas
// (1ª ocorrência = dark, demais = light), descartando o alpha.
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
			fmt.Printf("ghostty: %s não existe, pulando\n", path)
			continue
		}
		raw, err := os.ReadFile(path)
		if err != nil {
			fmt.Printf("ghostty: falha ao ler %s: %v\n", path, err)
			continue
		}
		content := string(raw)
		tinted := mixHex(g.base, baseHex, g.ratio)
		updated := regexp.MustCompile(`(?m)^background = #[0-9a-fA-F]{6}$`).ReplaceAllString(content, "background = "+tinted)
		if updated == content {
			fmt.Printf("ghostty/%s: já estava em dia\n", g.appearance)
			continue
		}
		if dryRun {
			fmt.Printf("ghostty/%s: (dry-run) mudaria\n", g.appearance)
			continue
		}
		if err := os.WriteFile(path, []byte(updated), 0o644); err != nil {
			fmt.Printf("ghostty: falha ao gravar %s: %v\n", path, err)
			continue
		}
		fmt.Printf("ghostty/%s: background -> %s\n", g.appearance, tinted)
	}
}

// syncFlatpakThemes copia os temas GTK3 do sistema para
// ~/.local/share/themes.
//
// Apps Flatpak não enxergam /usr/share/themes (o Flatpak monta o host em
// /run/host, fora do XDG_DATA_DIRS do app) e um symlink também não resolve,
// porque o alvo fica fora do sandbox. A única via que funciona é ter uma
// cópia real dentro de um diretório concedido.
//
// Recopia só quando a assinatura do tema de origem muda, ou seja, quando o
// pacote do sistema é atualizado.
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
			fmt.Printf("flatpak: %s ausente, pulando\n", source)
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
			fmt.Printf("flatpak: falha ao copiar %s: %v\n", name, err)
			continue
		}
		os.RemoveAll(destination)
		if err := os.Rename(temporary, destination); err != nil {
			fmt.Printf("flatpak: falha ao mover %s: %v\n", name, err)
		}
	}

	if err := os.MkdirAll(filepath.Dir(stampFile), 0o755); err != nil {
		fmt.Printf("flatpak: falha ao criar dir do stamp: %v\n", err)
		return
	}
	var sb strings.Builder
	for _, name := range []string{"adw-gtk3", "adw-gtk3-dark"} {
		fmt.Fprintf(&sb, "%s=%s\n", name, signatures[name])
	}
	if err := os.WriteFile(stampFile, []byte(sb.String()), 0o644); err != nil {
		fmt.Printf("flatpak: falha ao gravar stamp: %v\n", err)
		return
	}
	fmt.Println("flatpak: temas GTK3 copiados para ~/.local/share/themes")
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

// copyTree copia src para dst (dst não precisa existir). Symlinks são
// recriados como symlinks.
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

// syncIconTheme sincroniza o icon-theme com a variante Adwaita-<accent>
// (auto adwaita colors).
func syncIconTheme(accentName string, dryRun bool) bool {
	target, ok := iconThemeForAccent(accentName)
	if !ok {
		fmt.Printf("icon-theme: variante Adwaita-%s ausente, pulando\n", accentName)
		return false
	}
	current := gsettings("icon-theme")
	if current == target {
		fmt.Printf("icon-theme: já estava em '%s'\n", target)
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
	fmt.Printf("icon-theme: não foi possível gravar (atual '%s')\n", current)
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
	// localiza ou cria a seção [Settings]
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

	// coleta chaves existentes na seção (até a próxima seção ou fim)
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

	// insere as que faltam logo após o cabeçalho da seção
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

// syncGtkTheme sincroniza gtk-theme (apps legados) com o color-scheme do
// GNOME.
//
// O GNOME 50 não tem mais Adwaita-dark em /usr/share/themes, então um
// gtk-theme 'Adwaita-dark' (valor antigo) cai em HighContrast. Aqui
// forçamos o par adw-gtk3/adw-gtk3-dark, que é o que o gtk-theme-sync
// copia para Flatpak, e mantemos o settings.ini dos apps GTK3/GTK4 em dia
// (bug do GNOME 50 em que GTK4 ignora prefer-dark via gsettings).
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
				fmt.Printf("gtk-theme: não foi possível gravar (atual '%s')\n", current)
			}
		}
	} else {
		fmt.Printf("gtk-theme: já estava em '%s'\n", target)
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
				fmt.Printf("settings.ini: %s já estava em dia\n", path)
			} else {
				fmt.Printf("settings.ini: (dry-run) atualizaria %s\n", path)
			}
			continue
		}
		updated, err := updateSettingsIni(path, target, dark)
		if err != nil {
			fmt.Printf("settings.ini: falha em %s: %v\n", path, err)
			continue
		}
		if updated {
			fmt.Printf("settings.ini: %s atualizado\n", path)
			changed = true
		} else {
			fmt.Printf("settings.ini: %s já estava em dia\n", path)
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
		fmt.Fprintf(os.Stderr, "accent '%s' não reconhecido; nada alterado\n", name)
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

// monitor é o daemon: reaplica o tema/accent sempre que uma chave
// relevante mudar.
//
// O GNOME 50 redefine gtk-theme independentemente do color-scheme (e às
// vezes sem mudar o accent), então monitorar só essas duas chaves deixa o
// tema errado preso na tela. O gatilho por mtime do dconf também não é
// confiável; aqui usamos `gsettings monitor` para cada chave que o sync
// escreve.
func monitor() int {
	runOnce(false)

	events := make(chan monitorEvent, 16)
	streams := 0
	for _, key := range []string{"color-scheme", "accent-color", "gtk-theme"} {
		cmd := exec.Command("gsettings", "monitor", "org.gnome.desktop.interface", key)
		stdout, err := cmd.StdoutPipe()
		if err != nil {
			fmt.Fprintf(os.Stderr, "monitor: falha ao monitorar %s: %v\n", key, err)
			continue
		}
		if err := cmd.Start(); err != nil {
			fmt.Fprintf(os.Stderr, "monitor: falha ao monitorar %s: %v\n", key, err)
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
		fmt.Fprintln(os.Stderr, "monitor: nenhuma chave monitorada")
		return 1
	}

	for ev := range events {
		if ev.dead {
			return 1
		}
		fmt.Printf("monitor: %s mudou (%s)\n", ev.key, ev.line)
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
