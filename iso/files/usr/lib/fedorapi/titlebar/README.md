# titlebar

Go port of the patch that makes OpenCode Desktop on Linux behave
like on Windows (native-frame-less window + the app's own bar with
`titleBarOverlay`). Source: `EmanuProds/opencode-desktop-titlebar`
(Python script, kept as reference/legacy).

## What it does

Seven swaps of **the same byte size** inside `app.asar`
(main + renderer), swapping `win32`/`windows` tests for equivalent
checks that include Linux. The seventh hides the embedded update
button by emptying the titlebar items list (the `titlebar-item`
registry only loads this item; updates arrive via the image
rebuild). No asar rebuild, no offset shifting. If a snippet is
not found (bundle changed), **aborts without touching anything**.
After patching, validates the overlay snippet syntax with
`node --check` — without node or with parse error, exits with
error (never installs blindly).

## Build

```bash
go build -o titlebar .
```

## Usage

```bash
titlebar            # applies (idempotent)
titlebar --check    # exit 0 if all patched, 1 otherwise
titlebar --revert   # reverts to original snippets
```

Prerequisites: write access to `app.asar` (sudo on `/usr/lib` or
`/opt`) and `node` on PATH (or via mise) only for final validation.

Locates `app.asar` via `rpm -ql opencode-desktop`, `pacman -Ql
opencode-desktop-bin` or fallbacks (`/usr/lib/opencode-desktop`,
`/opt/opencode-desktop`, `/opt/OpenCode`).
