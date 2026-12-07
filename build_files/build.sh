#!/bin/bash
set -euxo pipefail

IMAGE=ghcr.io/bourbonfgiles/os_build
mapfile -t PACKAGES </ctx/packages

cp -avf /ctx/system_files/. /

# NVIDIA: open kernel module, driver, 32-bit libraries and container toolkit,
# from the akmods image built for this kernel. The script ships with it.
IMAGE_NAME=silverblue /tmp/akmods-rpms/ublue-os/nvidia-install.sh

# Repos this build adds exist only during it; the image ships none of them.
# Albert: never Rawhide, whose builds need a newer Qt than the release ships.
cat >/etc/yum.repos.d/albert.repo <<'REPO'
[albert]
name=albert
baseurl=https://download.opensuse.org/repositories/home:/manuelschneid3r/Fedora_$releasever/
gpgcheck=1
gpgkey=https://download.opensuse.org/repositories/home:/manuelschneid3r/Fedora_$releasever/repodata/repomd.xml.key
REPO
dnf5 config-manager addrepo --from-repofile=https://negativo17.org/repos/fedora-steam.repo
dnf5 -y copr enable scottames/ghostty
dnf5 -y copr enable lionheartp/Hyprland
dnf5 -y copr enable ublue-os/packages

# kernel-devel from the akmods image, so BCC's headers match the kernel exactly.
kver=$(rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}' kernel-core)
dnf5 -y install \
  "/tmp/kernel-rpms/kernel-devel-${kver}.rpm" \
  "/tmp/kernel-rpms/kernel-devel-matched-${kver}.rpm" \
  "${PACKAGES[@]}"

# Firefox (Zen is a Flatpak), the RPM app store, first-boot screens, and
# Fedora's update timers (uupd replaces them).
dnf5 -y remove firefox firefox-langpacks gnome-software gnome-tour gnome-initial-setup \
  ublue-os-update-services

for copr in scottames/ghostty lionheartp/Hyprland ublue-os/packages; do
  dnf5 -y copr disable "$copr"
done
rm -f /etc/yum.repos.d/albert.repo /etc/yum.repos.d/fedora-steam.repo \
  /etc/yum.repos.d/_copr:copr.fedorainfracloud.org:scottames:ghostty.repo \
  /etc/yum.repos.d/_copr:copr.fedorainfracloud.org:lionheartp:Hyprland.repo \
  /etc/yum.repos.d/_copr:copr.fedorainfracloud.org:ublue-os:packages.repo
# Their signing keys go too; Fedora's, negativo17's and Universal Blue's stay.
rpmkeys --list | awk '/manuelschneid3r|scottames|lionheartp/ {print $1}' | xargs -r rpmkeys --delete

# Albert starts with every GNOME login (Hyprland starts it from its own config).
install -Dm0644 /usr/share/applications/albert.desktop /etc/xdg/autostart/albert.desktop

# GDM's background is the wallpaper. GDM has no setting for it, so the rule
# goes into GNOME Shell's theme, rebuilt from the package's own copy each build.
dnf5 -y install glib2-devel
theme=/usr/share/gnome-shell/gnome-shell-theme.gresource
prefix=/org/gnome/shell/theme
work=$(mktemp -d)
# Paths stay relative to the prefix, so files in subfolders keep their place.
gresource list "$theme" >"$work/before.txt"
echo "<gresources><gresource prefix=\"$prefix\">" >"$work/theme.xml"
while read -r res; do
  rel=${res#"$prefix"/}
  mkdir -p "$work/src/$(dirname "$rel")"
  gresource extract "$theme" "$res" >"$work/src/$rel"
  echo "<file>$rel</file>" >>"$work/theme.xml"
done <"$work/before.txt"
echo '</gresource></gresources>' >>"$work/theme.xml"
for css in "$work"/src/gnome-shell-{dark,light}.css; do
  cat >>"$css" <<'CSS'

#lockDialogGroup {
  background: #16161d url("file:///usr/share/backgrounds/os_build/synthwave.png");
  background-repeat: no-repeat;
  background-size: cover;
  background-position: center; }
CSS
done
glib-compile-resources --sourcedir="$work/src" --target="$theme" "$work/theme.xml"
# The rebuilt theme must hold exactly the files the package's did.
diff <(sort "$work/before.txt") <(gresource list "$theme" | sort)
rm -rf "$work"
dnf5 -y remove glib2-devel

# The animated wallpaper's shader (dotfiles' Quickshell Wallpaper.qml), compiled
# by this Qt's own qsb so the two always match: SPIR-V, desktop GLSL, and GLSL
# ES 300, which Qt uses under Hyprland (ES 100 has no uint, which the shader uses).
# qt6-qtshadertools stays: albert depends on it.
dnf5 -y install qt6-qtshadertools
wp=/usr/share/backgrounds/os_build/synthwave
/usr/lib64/qt6/bin/qsb --glsl "300 es,330" -o "$wp/synthwave.frag.qsb" "$wp/synthwave.frag"

# The boot splash (Theme= in /etc/plymouth/plymouthd.conf), on the wallpaper. It
# goes into the initramfs below, so it shows the LUKS prompt.
install -m0644 /usr/share/backgrounds/os_build/synthwave.png /usr/share/plymouth/themes/synthwave/background.png

# k3d's runtime, its state reset at boot, kube.internal DNS, and updates.
systemctl enable podman.socket podman-clean-transient.service kube-internal-dns.service uupd.timer
systemctl disable rpm-ostreed-automatic.timer

# Updates must be signed by this repo's key; the base's own policy is kept.
jq --arg img "$IMAGE" '.transports.docker[$img] = [{
    type: "sigstoreSigned",
    keyPath: "/etc/pki/containers/os_build.pub",
    signedIdentity: {type: "matchRepository"}
  }]' /etc/containers/policy.json >/tmp/policy.json
install -m0644 /tmp/policy.json /etc/containers/policy.json
printf 'docker:\n  %s:\n    use-sigstore-attachments: true\n' "$IMAGE" \
  >/etc/containers/registries.d/os_build.yaml

# Last: the initramfs, rebuilt with the NVIDIA module (nvidia-install.sh's dracut
# config forces it in) and without host-specific trimming.
export DRACUT_NO_XATTR=1
dracut --no-hostonly --kver "$kver" --reproducible --add ostree -f "/usr/lib/modules/$kver/initramfs.img"
chmod 0600 "/usr/lib/modules/$kver/initramfs.img"
