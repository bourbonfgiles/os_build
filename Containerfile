FROM scratch AS ctx
COPY build_files /
COPY system_files /system_files

# NVIDIA's open kernel module and driver, prebuilt for the base's exact kernel.
# Both digests move together (Renovate groups them); verify.sh fails a mismatch.
FROM ghcr.io/ublue-os/akmods-nvidia-open:main-45@sha256:599079dcf2fa42eab24914303ca04da7f2889c4f87e5bf957ebc3243fac1bf13 AS nvidia

FROM ghcr.io/ublue-os/silverblue-main:45@sha256:c9a138ce4a71a5bb5d7df9f1de06485f5ed3df06b6ba228c01ccbe812eab5077

RUN --mount=type=bind,from=ctx,source=/,target=/ctx \
    --mount=type=tmpfs,dst=/tmp \
    --mount=type=bind,from=nvidia,source=/rpms,target=/tmp/akmods-rpms \
    --mount=type=bind,from=nvidia,source=/kernel-rpms,target=/tmp/kernel-rpms \
    --mount=type=cache,dst=/var/cache \
    --mount=type=cache,dst=/var/log \
    --mount=type=tmpfs,dst=/run \
    --mount=type=tmpfs,dst=/var/lib/dnf \
    --mount=type=tmpfs,dst=/var/lib/xkb \
    /ctx/build.sh

# Fails the build if anything that keeps the machine bootable or unlockable is missing.
RUN --mount=type=bind,from=ctx,source=/,target=/ctx \
    --mount=type=tmpfs,dst=/tmp \
    /ctx/verify.sh

RUN bootc container lint --fatal-warnings
