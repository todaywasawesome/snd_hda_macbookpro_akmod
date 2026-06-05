Name:           snd_hda_macbookpro
Version:        0.1.0
Release:        1%{?dist}
Summary:        Custom CS8409 HDA codec driver for Apple MacBook hardware
License:        GPL-2.0
URL:            https://github.com/danielgtaylor/snd_hda_macbookpro
BuildArch:      x86_64
Source0:        %{name}-%{version}.tar.gz
%global debug_package %{nil}

# Kernel version — set at build time via --define or auto-detected
%global kernel_version %(uname -r)

%description
Custom Cirrus Logic CS8409 HDA codec driver with Apple MacBook support.
Replaces the stock snd-hda-codec-cs8409 module to enable internal speakers
and headphone output on Apple hardware with CS8409 codec (2017 27" iMac,
MacBook Pro with phantom audio issue).

Installs the custom .ko to /lib/modules/.../extra/ and adds a modprobe
config to intercept loads of the stock driver and load our custom one instead.

%prep
%setup -q

%build
KERNEL="%{kernel_version}"
KERNEL_VER="$(echo $KERNEL | cut -d '-' -f1)"
MAJOR="$(echo $KERNEL_VER | cut -d '.' -f1)"
MINOR="$(echo $KERNEL_VER | cut -d '.' -f2)"
BUILDDIR="/var/tmp/%{name}-build"
HDA_DIR="${BUILDDIR}/hda"

mkdir -p "$BUILDDIR"

# Download kernel source if not already cached
if [[ ! -f "${BUILDDIR}/linux-${KERNEL_VER}.tar.xz" ]]; then
    wget -q -c "https://cdn.kernel.org/pub/linux/kernel/v${MAJOR}.x/linux-${KERNEL_VER}.tar.xz" \
        -P "$BUILDDIR" || \
    wget -q -c "https://cdn.kernel.org/pub/linux/kernel/v${MAJOR}.x/linux-${MAJOR}.${MINOR}.tar.xz" \
        -P "$BUILDDIR"
fi

# Extract just the HDA subtree (kernel 6.17+ uses sound/hda)
rm -rf "$HDA_DIR"
tar --strip-components=2 -xJf "${BUILDDIR}/linux-${KERNEL_VER}.tar.xz" \
    --directory="${BUILDDIR}/" "linux-${KERNEL_VER}/sound/hda" 2>/dev/null || \
tar --strip-components=2 -xJf "${BUILDDIR}/linux-${MAJOR}.${MINOR}.tar.xz" \
    --directory="${BUILDDIR}/" "linux-${MAJOR}.${MINOR}/sound/hda"

# Replace Makefiles to narrow build to Cirrus codec only
mv "${HDA_DIR}/Makefile" "${HDA_DIR}/Makefile.orig"
mv "${HDA_DIR}/common/Makefile" "${HDA_DIR}/common/Makefile.orig"
mv "${HDA_DIR}/codecs/Makefile" "${HDA_DIR}/codecs/Makefile.orig"
mv "${HDA_DIR}/codecs/cirrus/Makefile" "${HDA_DIR}/codecs/cirrus/Makefile.orig"

cp "makefiles/Makefile" "${HDA_DIR}/"
cp "makefiles/Makefile_common" "${HDA_DIR}/common/Makefile"
cp "makefiles/Makefile_codecs" "${HDA_DIR}/codecs/Makefile"
cp "makefiles/Makefile_cirrus" "${HDA_DIR}/codecs/cirrus/Makefile"

# Copy Apple-specific source files into kernel tree
cp "patch_cirrus/"*.h "${HDA_DIR}/codecs/cirrus/"

# Apply patches to kernel HDA source
pushd "$HDA_DIR"
patch -b -p1 < "%{_builddir}/%{name}-%{version}/patch_cs8409.c.diff"
patch -b -p1 < "%{_builddir}/%{name}-%{version}/patch_cs8409.h.diff"
popd

# Build the kernel module
make -C /lib/modules/"${KERNEL}"/build \
    CFLAGS_MODULE="-DAPPLE_PINSENSE_FIXUP -DAPPLE_CODECS -DCONFIG_SND_HDA_RECONFIG=1 -Wno-unused-variable -Wno-unused-function" \
    M="${HDA_DIR}" modules

%install
mkdir -p %{buildroot}/usr/lib/modules/%{kernel_version}/extra/%{name}
install -m 0644 /var/tmp/%{name}-build/hda/codecs/cirrus/snd-hda-codec-cs8409.ko \
    %{buildroot}/usr/lib/modules/%{kernel_version}/extra/%{name}/

# Install modprobe config to override stock driver with our custom one
mkdir -p %{buildroot}/etc/modprobe.d
cat > %{buildroot}/etc/modprobe.d/snd_hda_macbookpro.conf << 'EOF'
# Override the stock Cirrus CS8409 driver with Apple Mac-specific version.
install snd_hda_codec_cs8409 /sbin/modprobe --ignore-install snd_hda_codec_cs8409 ; /sbin/insmod /lib/modules/$(uname -r)/extra/snd_hda_macbookpro/snd-hda-codec-cs8409.ko
EOF

%post
/sbin/depmod -a 2>/dev/null || true

%postun
/sbin/depmod -a 2>/dev/null || true

%files
%license LICENSE
/usr/lib/modules/%{kernel_version}/extra/%{name}/snd-hda-codec-cs8409.ko*
/etc/modprobe.d/snd_hda_macbookpro.conf

%changelog
* Tue Jun  4 2026 Dan Garfield <dan.garfield@octopus.com> - 0.1.0-1
- Initial akmod build for Bazzite/Fedora 44
