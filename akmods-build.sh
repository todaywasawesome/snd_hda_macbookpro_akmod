#!/bin/bash
# akmods PRE_BUILD hook for snd_hda_macbookpro
# Called by the akmods system before running make.
# Sets up the kernel HDA source tree with Apple CS8409 patches applied.
#
# Environment variables set by akmods system:
#   AKMODS_KERNEL  - kernel version string (e.g. 6.19.14-ogc5.1.fc44.x86_64)
#   AKMODS_SRC     - source dir (/usr/src/akmods/snd_hda_macbookpro-version)
# The akmods system then runs:
#   make -C /lib/modules/$AKMODS_KERNEL/build M=$AKMODS_SRC modules

set -e

KERNEL="${AKMODS_KERNEL:-$(uname -r)}"
KERNEL_VER="$(echo "$KERNEL" | cut -d '-' -f1)"
MAJOR="$(echo "$KERNEL_VER" | cut -d '.' -f1)"
MINOR="$(echo "$KERNEL_VER" | cut -d '.' -f2)"

# Source directory contains our patch files
SRCDIR="${AKMODS_SRC:-$(dirname "$0")}"

# Build directory for kernel source extraction
BUILDDIR="/var/tmp/snd_hda_macbookpro-build"
HDA_DIR="${BUILDDIR}/hda"

mkdir -p "$BUILDDIR"

# Download kernel source if not already cached
if [[ ! -f "${BUILDDIR}/linux-${KERNEL_VER}.tar.xz" ]]; then
    echo "[snd_hda_macbookpro] Downloading kernel source ${KERNEL_VER}..."
    wget -q -c "https://cdn.kernel.org/pub/linux/kernel/v${MAJOR}.x/linux-${KERNEL_VER}.tar.xz" -P "$BUILDDIR" || {
        echo "[snd_hda_macbookpro] Trying base version ${MAJOR}.${MINOR}..."
        KERNEL_VER_FALLBACK="${MAJOR}.${MINOR}"
        wget -q -c "https://cdn.kernel.org/pub/linux/kernel/v${MAJOR}.x/linux-${KERNEL_VER_FALLBACK}.tar.xz" -P "$BUILDDIR" || {
            echo "[snd_hda_macbookpro] ERROR: Failed to download kernel source"
            exit 1
        }
        KERNEL_VER="$KERNEL_VER_FALLBACK"
    }
fi

# Extract just the HDA subtree (kernel 6.17+ uses sound/hda)
echo "[snd_hda_macbookpro] Extracting HDA source tree..."
rm -rf "$HDA_DIR"
tar --strip-components=2 -xzf "${BUILDDIR}/linux-${KERNEL_VER}.tar.xz" \
    --directory="${BUILDDIR}/" "linux-${KERNEL_VER}/sound/hda" 2>/dev/null || \
tar --strip-components=2 -xJf "${BUILDDIR}/linux-${KERNEL_VER}.tar.xz" \
    --directory="${BUILDDIR}/" "linux-${KERNEL_VER}/sound/hda"

# Replace Makefiles to narrow build to Cirrus codec only
mv "${HDA_DIR}/Makefile" "${HDA_DIR}/Makefile.orig"
mv "${HDA_DIR}/common/Makefile" "${HDA_DIR}/common/Makefile.orig"
mv "${HDA_DIR}/codecs/Makefile" "${HDA_DIR}/codecs/Makefile.orig"
mv "${HDA_DIR}/codecs/cirrus/Makefile" "${HDA_DIR}/codecs/cirrus/Makefile.orig"

cp "${SRCDIR}/makefiles/Makefile" "${HDA_DIR}/"
cp "${SRCDIR}/makefiles/Makefile_common" "${HDA_DIR}/common/Makefile"
cp "${SRCDIR}/makefiles/Makefile_codecs" "${HDA_DIR}/codecs/Makefile"
cp "${SRCDIR}/makefiles/Makefile_cirrus" "${HDA_DIR}/codecs/cirrus/Makefile"

# Copy Apple-specific source files into kernel tree
cp "${SRCDIR}/patch_cirrus/cirrus_apple.h" "${HDA_DIR}/codecs/cirrus/"
cp "${SRCDIR}/patch_cirrus/patch_cirrus_boot84.h" "${HDA_DIR}/codecs/cirrus/"
cp "${SRCDIR}/patch_cirrus/patch_cirrus_new84.h" "${HDA_DIR}/codecs/cirrus/"
cp "${SRCDIR}/patch_cirrus/patch_cirrus_real84.h" "${HDA_DIR}/codecs/cirrus/"
cp "${SRCDIR}/patch_cirrus/patch_cirrus_hda_generic_copy.h" "${HDA_DIR}/codecs/cirrus/"
cp "${SRCDIR}/patch_cirrus/patch_cirrus_real84_i2c.h" "${HDA_DIR}/codecs/cirrus/"

# Apply patches to kernel source
cd "$HDA_DIR"
patch -b -p1 < "${SRCDIR}/patch_cs8409.c.diff"
patch -b -p1 < "${SRCDIR}/patch_cs8409.h.diff"

# Now build the module using the kernel build system
echo "[snd_hda_macbookpro] Building module for kernel ${KERNEL}..."
make -C /lib/modules/"${KERNEL}"/build \
    CFLAGS_MODULE="-DAPPLE_PINSENSE_FIXUP -DAPPLE_CODECS -DCONFIG_SND_HDA_RECONFIG=1 -Wno-unused-variable -Wno-unused-function" \
    M="${HDA_DIR}" modules

echo "[snd_hda_macbookpro] Build complete."

# Copy the built module to the akmods source dir so the standard akmods
# install process picks it up
mkdir -p "${SRCDIR}/build/hda/codecs/cirrus"
cp "${HDA_DIR}/codecs/cirrus/snd-hda-codec-cs8409.ko" "${SRCDIR}/build/hda/codecs/cirrus/"

echo "[snd_hda_macbookpro] Module ready at ${SRCDIR}/build/hda/codecs/cirrus/snd-hda-codec-cs8409.ko"
