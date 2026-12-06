FROM scratch AS ctx
COPY build_files /
COPY system_files /system_files

# NVIDIA's open kernel module and driver, prebuilt for the base's exact kernel.
# Both digests move together (Renovate groups them); verify.sh fails a mismatch.
FROM ghcr.io/ublue-os/akmods-nvidia-open:main-45@sha256:dd7229b7d1ad795e7e598d85ea05367f625235483b53ef45428bc0ded27014b5 AS nvidia

FROM ghcr.io/ublue-os/silverblue-main:45@sha256:dc8cb79e022076fac49731a7763483d19937e45e481d9725a184bdc3479a06dd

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
