#!/bin/bash
# Build-time guards. Each failure names what would break on the machine.
set -uo pipefail

IMAGE=ghcr.io/bourbonfgiles/os_build
failures=0
fail() { echo "VERIFY FAILED: $*" >&2; failures=$((failures + 1)); }

kver=$(rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' kernel-core | head -1)
initramfs=/usr/lib/modules/$kver/initramfs.img

# Encryption: the initramfs can unlock the system drive.
[[ -s /usr/lib/modules/$kver/vmlinuz ]] || fail "no vmlinuz for kernel $kver: the machine will not boot"
[[ -f $initramfs ]] || fail "no initramfs for kernel $kver: the machine will not boot"
lsinitrd -m "$initramfs" >/tmp/modules 2>/dev/null
for module in crypt systemd-cryptsetup btrfs; do
  grep -qx "$module" /tmp/modules || fail "initramfs lacks dracut module '$module': the LUKS system drive cannot be unlocked"
done
lsinitrd "$initramfs" >/tmp/files 2>/dev/null
grep -q 'kernel/drivers/md/dm-crypt.ko' /tmp/files ||
  fail "initramfs lacks dm-crypt.ko: the LUKS system drive cannot be unlocked"

# Encryption: the image adds no unlock configuration of its own.
[[ -s /etc/crypttab ]] && fail "image ships /etc/crypttab entries"
compgen -G '/etc/cryptsetup-keys.d/*' >/dev/null && fail "image ships LUKS keyfiles in /etc/cryptsetup-keys.d"
compgen -G '/usr/lib/systemd/system/*.wants/systemd-cryptsetup@*' >/dev/null &&
  fail "image enables a systemd-cryptsetup unit"

# NVIDIA: the kernel module must match the image's kernel.
rpm -q kmod-nvidia >/dev/null || fail "kmod-nvidia missing: no NVIDIA driver"
[[ -n $(find "/usr/lib/modules/$kver" -name 'nvidia.ko*' -print -quit) ]] ||
  fail "no nvidia.ko for kernel $kver: the base and akmods digests have different kernels"
[[ $(rpm -q --qf '%{VERSION}' kmod-nvidia) == $(rpm -q --qf '%{VERSION}' nvidia-driver) ]] ||
  fail "kmod-nvidia and nvidia-driver versions differ: the GPU will not initialise"
grep -q '/nvidia\.ko' /tmp/files ||
  fail "initramfs lacks nvidia.ko: no early KMS, so the LUKS prompt and GDM may not show"
nvver=$(rpm -q --qf '%{VERSION}' kmod-nvidia)
grep -q "firmware/nvidia/$nvver/gsp_ga10x.bin" /tmp/files ||
  fail "initramfs lacks NVIDIA's GSP firmware for $nvver: nvidia.ko can't start the GPU, so the LUKS prompt may not show"
grep -qE 'drm/nouveau/|firmware/(amdgpu|radeon|i915|xe)/' /tmp/files &&
  fail "initramfs has nouveau or another vendor's GPU firmware: 90-os_build-gpu.conf no longer applies (~140 MB more for GRUB to load)"

# Windows games: Proton uses /dev/ntsync, which needs the module loaded at boot.
modinfo -k "$kver" ntsync >/dev/null 2>&1 || fail "kernel $kver has no ntsync module"
grep -qx ntsync /usr/lib/modules-load.d/ntsync.conf || fail "ntsync is not loaded at boot"

# k3d on rootful Podman exhausts root's inotify instances at Fedora's 128.
grep -qx 'fs.inotify.max_user_instances = 8192' /usr/lib/sysctl.d/60-inotify.conf ||
  fail "inotify instance limit not raised: sudo fails with \"Too many open files\" once k3d runs"

grep -qx 'kernel.sysrq = 176' /usr/lib/sysctl.d/60-sysrq.conf ||
  fail "SysRq not set to 176: Alt+PrtSc+S, U, B can't reboot cleanly after a freeze"

# BCC compiles against the running kernel's headers.
[[ $(rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}' kernel-devel-matched 2>/dev/null) == "$kver" ]] ||
  fail "kernel-devel-matched does not match kernel $kver: BCC tools will not compile"

# Added packages; the removed ones stay out.
for package in $(</ctx/packages); do
  rpm -q "$package" >/dev/null || fail "package $package missing"
done
for package in firefox gnome-software gnome-tour gnome-initial-setup ublue-os-update-services; do
  rpm -q "$package" >/dev/null && fail "package $package should have been removed"
done
systemctl is-enabled -q gdm.service || fail "gdm.service is not enabled: no graphical login"
[[ -f /usr/share/wayland-sessions/hyprland.desktop ]] || fail "no Hyprland session: GDM will not offer it"
missing=$(ldd /usr/bin/albert 2>/dev/null | grep -c 'not found')
[[ $missing -eq 0 ]] || fail "albert has $missing missing libraries"
[[ -f /etc/xdg/autostart/albert.desktop ]] || fail "albert autostart entry missing"
[[ -f /usr/share/backgrounds/os_build/synthwave.png ]] || fail "synthwave wallpaper missing: GDM and Hyprland show none"
for f in back.png aux.png synthwave.frag.qsb; do
  [[ -s /usr/share/backgrounds/os_build/synthwave/$f ]] || fail "animated wallpaper's $f missing: Quickshell's desktop stays black"
done
grep -q 'GLSL 300 es' <<<"$(/usr/lib64/qt6/bin/qsb --dump /usr/share/backgrounds/os_build/synthwave/synthwave.frag.qsb)" ||
  fail "wallpaper shader lacks GLSL ES 300: Qt can't draw it under Hyprland and the desktop stays black"
grep -aq 'os_build/synthwave.png' /usr/share/gnome-shell/gnome-shell-theme.gresource ||
  fail "GNOME Shell theme lacks the GDM background rule: the login screen stays grey"
for f in synthwave.script background.png; do
  grep -q "plymouth/themes/synthwave/$f" /tmp/files || fail "initramfs lacks the synthwave splash's $f: Fedora's grey splash shows"
done
grep -q 'plymouth/script.so' /tmp/files || fail "initramfs lacks Plymouth's script plugin: the synthwave splash can't run"

# No third-party build repos may leak into the image.
grep -rlsE 'manuelschneid3r|scottames|lionheartp|ublue-os:packages|fedora-steam' /etc/yum.repos.d &&
  fail "build-only repo files left in /etc/yum.repos.d"
rpmkeys --list | grep -E 'manuelschneid3r|scottames|lionheartp' && fail "build-only repo signing keys left in the rpm keyring"

# Local cluster: k3d's rootful Podman socket, kube.internal DNS, DNS over TLS.
for unit in podman.socket podman-clean-transient.service kube-internal-dns.service; do
  systemctl is-enabled -q "$unit" || fail "$unit is not enabled: the k3d cluster or kube.internal will not work"
done
grep -qF '10.89.0.250' /usr/lib/systemd/system/kube-internal-dns.service ||
  fail "kube-internal-dns.service doesn't point at 10.89.0.250: kube.internal won't reach the cluster's BIND"
grep -qx 'DNSOverTLS=yes' /usr/lib/systemd/resolved.conf.d/dns-over-tls.conf || fail "DNS over TLS is not on"
# The power key is logind's everywhere; the dotfiles' power-key-inhibit.service
# holds it only while Hyprland runs, so GDM and the console keep a clean shutdown.
! grep -rqs '^HandlePowerKey=' /usr/lib/systemd/logind.conf.d /etc/systemd/logind.conf.d ||
  fail "a logind drop-in sets HandlePowerKey: the power key misbehaves at GDM and the console"
jq -e '.name == "podman" and .dns_enabled' /etc/containers/networks/podman.json >/dev/null ||
  fail "default podman network has no DNS: rootful containers query Cloudflare in plain text"

# Updates: uupd stages the OS and updates Flatpaks and Homebrew; nothing else may.
systemctl is-enabled -q uupd.timer || fail "uupd.timer is not enabled: no automatic updates"
systemctl is-enabled -q rpm-ostreed-automatic.timer && fail "rpm-ostreed-automatic.timer is enabled alongside uupd"

# Updates: this image's signature policy must be valid and point at a real key.
jq -e --arg img "$IMAGE" '.transports.docker[$img][0].type == "sigstoreSigned"' \
  /etc/containers/policy.json >/dev/null || fail "policy.json has no sigstoreSigned entry for $IMAGE: updates cannot be verified"
key=$(jq -r --arg img "$IMAGE" '.transports.docker[$img][0].keyPath' /etc/containers/policy.json)
cmp -s "$key" /ctx/system_files/etc/pki/containers/os_build.pub ||
  fail "signing public key $key is missing or not this repo's: every later update would be refused"
grep -q 'use-sigstore-attachments: true' <<<"$(grep -A1 -F "$IMAGE:" /etc/containers/registries.d/os_build.yaml)" ||
  fail "registries.d doesn't read signatures attached to $IMAGE: every later update would be refused"

if ((failures)); then
  echo "$failures verify check(s) failed" >&2
  exit 1
fi
echo "verify: all checks passed (kernel $kver)"
