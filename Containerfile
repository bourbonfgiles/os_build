FROM scratch AS ctx
COPY build_files /
COPY system_files /system_files

# NVIDIA's open kernel module and driver, prebuilt for the base's exact kernel.
# Both digests move together (Renovate groups them); verify.sh fails a mismatch.
FROM ghcr.io/ublue-os/akmods-nvidia-open:main-45@sha256:d4009ae45e9aab43ef30e37f283b55a190c15cf6b8ebc04d7ab03e4f11ec75bb AS nvidia

FROM ghcr.io/ublue-os/silverblue-main:45@sha256:d4886aacda2845a33a3eda142d6d56aa7d5d519ce00ac2f1f662921336a6b567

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
