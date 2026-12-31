# os_build

`ghcr.io/bourbonfgiles/os_build:latest`: Fedora Silverblue with NVIDIA's open driver as a cosign-signed [bootc](https://bootc.dev) image: GNOME and Hyprland, native Steam, Albert, Ghostty, eBPF tooling and the host side of the [dotfiles](https://github.com/bourbonfgiles/dotfiles) k3d cluster. The platform on that cluster is [kube_local](https://github.com/bourbonfgiles/kube_local).

![Three repos, one machine: os_build is the bootc image (packages, system config, signing); dotfiles is chezmoi ($HOME, Homebrew, Flatpaks, the k3d cluster); kube_local is the cluster platform, run by Flux](docs/images/repos.svg)

**The image is the OS: change it by pull request, and every machine updates itself from the signed build.**

![From a change to your machine: Renovate, a pull request or the weekly cron starts CI (build.sh, verify.sh, bootc container lint); on main every tag is pushed and each digest signed with cosign; uupd runs bootc upgrade, applied on the next reboot](docs/images/updates.svg)

## Files

| File | Does |
|---|---|
| `Containerfile` | `FROM silverblue-main:45` with NVIDIA from `akmods-nvidia-open:main-45` (both digest-pinned), runs `build.sh`, `verify.sh`, `bootc container lint` |
| `build_files/packages` | Packages added to the base |
| `build_files/build.sh` | Installs NVIDIA, then `packages` from build-only repos; removes Firefox, GNOME Software and the first-boot screens; Albert autostart; enables units and `uupd`; adds the signature policy; rebuilds the initramfs |
| `build_files/verify.sh` | Fails the build if the image wouldn't boot, verify updates, or ship what it should |
| `system_files/` | Copied onto `/`: cosign public key, DNS over TLS, DNS-enabled default `podman` network, rootful `podman.socket` for `wheel`, Podman's state reset at boot before `uupd`, `k8s-file` logging for every Podman container (for k3d), `kube.internal` DNS, `ntsync` loaded at boot (Proton), inotify instance limit raised (k3d), SysRq S/U/B (Alt+PrtSc, safe reboot after a freeze), initramfs without nouveau or other GPU vendors' firmware |
| `.github/workflows/build.yml` | Build, rechunk, tag; on `main` push every tag, sign each digest and attach a signed SPDX SBOM |
| `.github/renovate.json5` | Bumps both base digests in one PR, automerges on green |

## Rules

- Repos `build.sh` adds exist only during the build: Albert's OBS repo (`Fedora_$releasever`, never Rawhide), the Ghostty, Hyprland (`lionheartp/Hyprland`) and `ublue-os/packages` (uupd) COPRs, and negativo17's Steam repo. The base's own repos (negativo17 multimedia, Universal Blue's) stay.
- The base and NVIDIA images move together: `nvidia.ko` is built for one exact kernel.
- The image is trusted by its cosign key. CI checks both base images against Universal Blue's (`ublue-os.pub`) before building.
- On the machine, only this image, Universal Blue's, toolbx's and Red Hat's need a signature; other registries are accepted unsigned.
- Steam stays native.

## Changes

| Change | How |
|---|---|
| Add or remove a package | Edit `build_files/packages` → PR → merge |
| Update now | `sudo bootc upgrade` |
| Roll back | `sudo bootc rollback`, or the previous GRUB entry. The next update brings the same image back: [stay on a good one](#stay-on-a-good-image) until it's fixed |
| Fedora 46 | PR both `45` tags → `46` (`silverblue-main:46`, `akmods-nvidia-open:main-46`). Red usually means Albert's OBS or a COPR has no Fedora 46 build yet |

### Stay on a good image

`uupd` updates to `latest` every day, which undoes a rollback. Follow a dated
tag instead (`<date>-<commit>`, on the package's page on GitHub):

```bash
sudo bootc switch --enforce-container-sigpolicy ghcr.io/bourbonfgiles/os_build:<date>-<commit>
```

Switch back to `:latest` the same way once it's fixed. To keep a deployment
that works whatever later updates do, pin it: `sudo ostree admin pin 0`.

## Cosign key

The key in `SIGNING_SECRET` signs every image; each machine trusts the public
half in `system_files/etc/pki/containers/os_build.pub`.

### What an image contains

Each digest carries an SBOM signed with the same key: every package and its
version, COPR packages included. To list them for the image you run:

```bash
cosign verify-attestation --key cosign.pub --type spdxjson --insecure-ignore-tlog=true \
  ghcr.io/bourbonfgiles/os_build@"$(sudo bootc status --json | jq -r .status.booted.image.imageDigest)" \
  | jq -r .payload | base64 -d | jq -r '.predicate.packages[] | "\(.name) \(.versionInfo)"' | sort
```

### Rotate

1. Add the new public key beside the old (`keyPaths`), and build.
2. Swap `SIGNING_SECRET` for the new private key, and build.
3. Drop the old key.

### Lost

1. `cosign generate-key-pair`.
2. Put the new `cosign.pub` in the repo root and in
   `system_files/etc/pki/containers/os_build.pub`.
3. `gh secret set SIGNING_SECRET < cosign.key`, then merge.
4. Each machine still trusts the old key and rejects the new signature. Copy
   the new `os_build.pub` over `/etc/pki/containers/os_build.pub` on each, then
   `sudo bootc upgrade`.

> [!IMPORTANT]
> Keep `cosign.key` offline, never in the repo.

### Leaked

1. `sudo systemctl disable --now uupd.timer` on each machine.
2. Rotate as for a lost key, at once.
3. Check the GHCR package versions and Actions runs for images CI didn't
   build.
4. Once you've traced the new image to your own run, put the new key on each
   machine as for a lost key, then re-enable the timer.

## Install

![Installing on a new machine: the Fedora Silverblue ISO on the system disk only, verify, pin and switch, enforce signatures after the reboot, enrol the NVIDIA module key, then dotfiles' bootstrap.sh](docs/images/install.svg)

1. Fedora Silverblue ISO, installed to the system disk only.

   > [!CAUTION]
   > Leave the data drive unticked and never choose "reclaim space". Check with `lsblk -o NAME,SIZE,FSTYPE,MODEL` in the live session.

2. Pin stock Silverblue as a fallback, then switch:

   ```bash
   cosign verify --key cosign.pub ghcr.io/bourbonfgiles/os_build:latest
   sudo ostree admin pin 0
   sudo bootc switch --apply ghcr.io/bourbonfgiles/os_build:latest
   ```

   This switch can't verify: stock Silverblue's policy doesn't know this key yet, so `cosign verify` is the check.

3. After the reboot, enforce signatures:

   ```bash
   sudo bootc switch --enforce-container-sigpolicy ghcr.io/bourbonfgiles/os_build:latest
   ```

4. Enrol the key that signs the NVIDIA module. Fedora's kernel boots without it, but Secure Boot refuses `nvidia.ko` until it's enrolled:

   ```bash
   sudo mokutil --import /etc/pki/akmods/certs/akmods-ublue.der
   ```

   Pick a one-time password, reboot, and at the blue MOK screen choose Enroll MOK and enter it.

5. Run `dotfiles`' `bootstrap.sh`.

## Troubleshooting

Start with `sudo bootc status` and `journalctl -u uupd -b`.

| Symptom | Cause | Fix |
|---|---|---|
| CI: `Could not depsolve` … `nothing provides libQt6Core…` | A repo built for a newer Fedora than the base | Point it at `Fedora_$releasever`, or wait |
| CI: `mesa-… .i686 conflicts with file from package mesa-… .x86_64` | The pinned base is older than the RPM repos | Merge Renovate's base images PR, or bump both digests by hand |
| CI: `VERIFY FAILED: …` | A guard caught a broken image | Fix the cause, never the check |
| CI: `Lint warning:` / `Lint error:` | Files left in `/run`, `/tmp` or `/var` | `tmpfs` mount for that path in the `Containerfile` |
| `Cannot connect to the Docker daemon` | `podman.socket` down, or not in `wheel` | `systemctl status podman.socket` |
| `*.kube.internal` doesn't resolve | Cluster down or unit failed | `kube-up`, `systemctl status kube-internal-dns`, `resolvectl status k3d0` |
| k3d node fails with `creating resolv.conf … no such file`, `podman ps` shows a container "Up" since before the boot | Something created `/run/libpod/alive` before Podman reset its state (`bootc upgrade` does) | `sudo systemctl stop podman.service podman.socket && sudo rm /run/libpod/alive && sudo podman ps -a && sudo systemctl start podman.socket` |
| Rootful container's `/etc/resolv.conf` lists `1.1.1.1` | `/etc/containers/networks/podman.json` missing or edited | Restore from `system_files/`, `sudo systemctl restart podman.socket` |
| No update for over a week | CI failing, Renovate stopped, workflow disabled | Actions tab, Renovate's dashboard issue |
| `A signature was required, but no signature exists` | Signing step failed | The "Sign container image" step |
| `cryptographic signature verification failed` | `SIGNING_SECRET` doesn't match the image's public key | [Rotate the cosign key](#rotate) |
| CI: `VERIFY FAILED: no nvidia.ko for kernel …` | Renovate's PR has a base digest whose kernel the NVIDIA image hasn't caught up with | Wait for the next `akmods-nvidia-open` build; Renovate updates the same PR |
| No GPU driver: `nvidia-smi` fails, `dmesg` shows `Key was rejected by service` | Universal Blue's module key isn't enrolled | Install step 4 |
| Hyprland login returns to GDM | A config error in `~/.config/hypr/hyprland.lua` | Log in to GNOME, run `Hyprland --verify-config` |
| `sudo` prints "Too many open files" broadcasts while k3d runs | Root's inotify instances exhausted (`fs.inotify.max_user_instances` 128) | `sysctl fs.inotify.max_user_instances` should be 8192; `sudo sysctl -w fs.inotify.max_user_instances=8192` |
| Proton game slower than before | `/dev/ntsync` missing | `lsmod \| grep ntsync`; `sudo modprobe ntsync` |
| Boots but GPU or a game is broken | Base or package regression | Fix forward; `sudo bootc rollback` gets you running meanwhile; diff `rpm -qa` between deployments |

## Diagrams

SVGs in `docs/images/`, generated by `docs/images/cards.py`. Edit the text
there and run `python3 docs/images/cards.py`.
