# Local runner — ISO generation (fedorapi)

> **STATUS (2026-12-21): NOT IN USE.** The workflows (`build.yml` and
> `iso.yml`) went back to the **GitHub-hosted runner** (ubuntu-latest)
> — the local runner stays registered and idle (`~/actions-runner/`),
> and the wrapper remains installed on the machine. This directory
> stays documented in case local generation is resumed.
>
> **Known bug from the 1st local test (2026-12-21):** `build-payload`
> failed with a timeout on the inner pull to ghcr.io — the Fedora
> **root-podman bridge + firewalld** blocks container NAT/forwarding
> (the outer pull, on the host network, worked). Fix already applied
> in the repo: `--network=host` on the wrapper's `podman build` and
> `podman run` — **not yet tested in a real build**. Before resuming:
> re-dispatch `iso.yml` with a local `runs-on` and validate.

ISO generation (`generate-iso` / `iso.yml`) runs on the self-hosted
runner `fedorapi-notebook` (this notebook). Unlike the image build
(`build.yml`, which runs rootless), the ISO **requires root**: the
payload is built with `podman build --cap-add sys_admin` (`installer/
build.sh` mounts internal filesystems) and titanoboa runs `podman run
--cap-add sys_admin` with the image from the **root podman** storage
(BTRFS loop bind-mounted onto `/var/lib/containers/storage`).

## Security (no-sudo policy)

Instead of granting sudo to a battery of binaries, there is **one**
entry in `/etc/sudoers.d/fedorapi-iso`:

```
emanuel ALL=(root) NOPASSWD: /usr/local/libexec/fedorapi-iso-priv.sh *
```

I.e. passwordless sudo only executes the **wrapper**
`fedorapi-iso-priv.sh` — a **root-owned** (0755) script with fixed
subcommands (`mount-storage`, `build-payload`, `titanoboa`,
`umount-storage`, `status`). The workflow cannot alter the script (it
is root-owned); when updating it in the repo, you must **reinstall**
(below).

## Installation (once, asks for the password once)

```bash
cd ~/Projects/Scripts/fedorapi
bash runner/install.sh
```

Installs:

| File | Permissions | Purpose |
|---|---|---|
| `/usr/local/libexec/fedorapi-iso-priv.sh` | 0755 root | privileged wrapper |
| `/usr/local/libexec/fedorapi-titanoboa-build_iso.sh` | 0440 root | titanoboa's vendored `build_iso.sh` (pin `cb43b4bd`) |
| `/etc/sudoers.d/fedorapi-iso` | 0440 root | the sudoers line above |

`install.sh` runs `visudo -c` (syntax check) and a `sudo -n ... status`
at the end (passwordless test).

**To uninstall:**
```bash
sudo rm /usr/local/libexec/fedorapi-iso-priv.sh \
        /usr/local/libexec/fedorapi-titanoboa-build_iso.sh \
        /etc/sudoers.d/fedorapi-iso
```

## How the pipeline runs

1. `mount-storage` — **110G sparse** BTRFS loop at
   `/mnt/podman-storage.img` (mounted with `compress-force=zstd:2`),
   bind-mounted onto `/var/lib/containers/storage`; resets the root
   podman storage (should be empty — everyday podman is rootless).
   Self-healing: cleans orphan mounts/loops from interrupted runs.
2. `build-payload <tag> <workspace>` — builds the payload (`installer/`)
   in root podman, with `TMPDIR` inside the loop (layers staged
   compressed with zstd instead of `/var/tmp`).
3. `titanoboa <img> <outdir> <uid:gid>` — `quay.io/fedora` container
   running the vendored `build_iso.sh`: mksquashfs (zstd-19) of the
   payload mounted at `/rootfs` + kernel/initrd/grub/EFI + xorriso →
   `<outdir>/<label>.iso`. The final ISO lands in **`~/fedorapi-iso/`**
   (that is where you flash it to Ventoy from).
4. `umount-storage` (always at the end, `if: always()`) — unmounts,
   detaches the loop and **deletes the .img** (frees the ~30GB really
   used).

## Disk

- During the build: ~30GB really used inside the loop (sparse — the
  `truncate 110G` does not allocate) + ~10GB for the ISO.
- The workflow **checks for 45GB free** beforehand (and runs `podman
  image prune -f`, removing only `<none>` images from the rootless
  storage — the cached tagged base stays).
- The ISO (~10GB) stays in `~/fedorapi-iso/` until the next generation
  (the wrapper deletes the previous one before creating a new one).

## Troubleshooting

- `sudo -n /usr/local/libexec/fedorapi-iso-priv.sh status` — mounts/
  loop/disk with no side effects.
- Dangling mount/loop after a reboot: `mount-storage` self-heals
  (cleanup_stale).
- The runner dies at reboot (user process): reactivate with
  `cd ~/actions-runner/fedorapi && ./run.sh`.
- Wrapper updated in the repo but the build uses the old version: run
  `bash runner/install.sh` again.

## Reverting to GitHub (whenever you want)

In `iso.yml`: `runs-on: ubuntu-latest` + reinstall the free-disk step
and the `ublue-os/titanoboa` action (see the file's history) +
uninstall the three files above.
