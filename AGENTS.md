# fedorapi — agent instructions

## Language rule (mandatory)

**All code comments, code, commit messages, documentation and AGENTS.md itself must be in English.** No Portuguese text may be added to any tracked file (except user-visible data that is intentionally localized, e.g. dictionary names like `pt-BR`/`pt_BR`, package names, or strings matched programmatically).

- Comments: English only — explain _why_, not _what_.
- Strings/logs/echo messages in scripts: English.
- Documentation (README, REMOVALS.md, DEVELOP.md if it existed, etc.): English.
- AGENTS.md: English.
- Commit messages: English, conventional format, title only (per repo convention).
- PRs/issues: English, conventional.

## Repository structure

```
fedorapi/
├── .github/workflows/       # CI: build-image (BlueBuild) + generate-iso (titanoboa)
├── AGENTS.md                # this file — English only
├── DEVELOP.md               # DELETED — do not recreate
├── README.md                # repo-level overview (English)
├── install.sh               # post-install runner (mutable system, not the ISO)
├── michele.sh               # lean dev profile variant
├── lib/                     # install.sh helpers + phases
│   ├── common.sh
│   └── phases/01.sh … 17.sh
├── scripts/verify.sh        # validation oracle
├── runner/                  # local (self-hosted) ISO runner artifacts — NOT used by GitHub Actions
│   ├── fedorapi-iso-priv.sh
│   ├── titanoboa-build_iso.sh
│   ├── install.sh
│   ├── fedorapi-iso.sudoers
│   └── README.md
├── installer/               # titanoboa payload: Containerfile + build.sh + iso.yaml + logo
├── iso/                     # BlueBuild recipe for the immutable image
│   ├── recipes/
│   │   ├── recipe.yml       # main recipe (modules in order)
│   │   ├── packages.yml     # layered RPMs + repos/keys
│   │   ├── flatpaks.yml     # system flatpaks (default-flatpaks@v2)
│   │   └── systemd.yml      # systemd services
│   ├── files/               # payload files -> /etc, /usr at build time
│   │   ├── scripts/01-20.sh # build-time customization scripts
│   │   ├── etc/...          # dconf, skel, kernel cmdline, systemd units, env
│   │   ├── usr/...          # Plymouth, Go vendor tree, icons, plymouth theme
│   │   └── dnf/*.repo       # vendored repo files
│   ├── Containerfile        # BlueBuild placeholder
│   ├── README.md            # ISO-specific docs (English)
│   └── REMOVALS.md          # removed packages rationale (English)
└── cosign.pub               # cosign public key (signing verification)
```

## Key conventions

- **Branch**: work on `develop`; task branches like `feat/short-description` (pt-BR slug allowed in branch names only).
- **Merges**: rebase task branch onto target, fast-forward — no merge commits.
- **Security**: no secrets in code; API keys live in `~/.config/opencode/secrets/*.key` referenced via `{file:...}` in `opencode.json`.
- **Build-time payloads**: avoid `/usr/local`, `/opt`, `/var` (dropped by ostree commit). Use `/usr/bin`, `/usr/lib`, `/usr/share`, `/etc`.
- **LSPs**: repo/COPR where available; npm-only via bun (`BUN_INSTALL=/usr`). No mise-managed LSP installs.
- **Secure Boot**: OGC kernel + akmods signed by Universal Blue key; enrollment password `universalblue`.

## Do not

- Do not add Portuguese comments, logs, docs, or commit messages.
- Do not recreate DEVELOP.md.
- Do not commit secrets, tokens, or API keys.
- Do not use `rpm -erase` (single dash); use `rpm -e` or `rpm --erase`.

## Validation

Before committing code changes:
- `bash -n` on every edited `.sh` file
- `python3 -c "import yaml; yaml.safe_load(open(f))"` on edited `.yml` files
- `bluebuild validate --all-errors ./iso/recipes/recipe.yml` after touching recipe/modules
- Re-grep for Portuguese (accented chars + PT words) in project files