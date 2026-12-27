<p align="center">
  <img src="iso/files/usr/share/pixmaps/fedorapi.png" alt="fedorapi" width="420">
</p>


Immutable Fedora image (bootc/atomic) based on Bluefin Classic, customized for
development, everyday use and gaming on Lenovo Ideapad 3 15ALC6.

The image is built with BlueBuild and published to GHCR as two editions:

- **Standard (lean)**: `ghcr.io/emanuprods/fedorapi:stable` — minimal base + shell
  (Ghostty, Starship), stock Bluefin kernel, Mesa freeworld and baked repos.
  Firefox Flatpak is the only added app; no extra dev tooling is layered.
- **Custom (full)**: `ghcr.io/emanuprods/fedorapi:custom` — complete edition with
  dev tools, apps, gaming stack and flatpaks.

Each edition has a production channel (`stable`/`custom`) and a testing channel
(`develop`/`custom-develop`), plus dated snapshots.

## Layout

```
fedorapi/
├── .github/workflows/     # build-image, build-image-custom, generate-iso, generate-iso-custom
├── installer/             # titanoboa payload (Containerfile, build.sh, iso.yaml)
├── iso/
│   ├── recipes/           # BlueBuild recipes and module files
│   ├── files/             # payload files (scripts, skel, dconf, plymouth, etc.)
│   └── README.md          # ISO-specific documentation
├── runner/                # local (self-hosted) ISO runner helpers
├── cosign.pub             # cosign public key
├── install.sh             # legacy mutable post-install runner
└── lib/                   # helpers and phases for install.sh
```

## CI/CD

- `build-image` builds and publishes the Standard edition.
- `build-image-custom` builds and publishes the Custom edition.
- `generate-iso` produces `fedorapi.iso` from the Standard image.
- `generate-iso-custom` produces `fedorapi-custom.iso` from the Custom image.

## Validation

```bash
bash -n iso/files/scripts/*.sh
python3 -c "import yaml; [yaml.safe_load(open(f)) for f in ['iso/recipes/recipe-lean.yml','iso/recipes/recipe-custom.yml']]"
cd iso && bluebuild validate recipes/recipe-lean.yml && bluebuild validate recipes/recipe-custom.yml
```

## Legacy post-install

`install.sh` and `lib/` provide the original mutable post-installation flow and
are kept for reference. New work targets the immutable image above.

## License

MIT — Emanuel Pereira
