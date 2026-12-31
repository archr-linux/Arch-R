# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2009-2016 Stephan Raue (stephan@openelec.tv)
# Copyright (C) 2018-present Team LibreELEC (https://libreelec.tv)
# Copyright (C) 2023 JELOS (https://github.com/JustEnoughLinuxOS)

PKG_NAME="util-linux"
PKG_VERSION="2.41.6"
PKG_SHA256="e596083744e746be7d2823b62b43f4418dd7bf56303b4dc09e6fe8112fe3d7ed"
PKG_REV="1"
PKG_LICENSE="GPL"
PKG_URL="https://www.kernel.org/pub/linux/utils/util-linux/v$(get_pkg_version_maj_min)/${PKG_NAME}-${PKG_VERSION}.tar.xz"
PKG_DEPENDS_HOST="ccache:host autoconf:host automake:host intltool:host libtool:host pkg-config:host"
PKG_DEPENDS_TARGET="toolchain"
PKG_DEPENDS_INIT="toolchain"
PKG_LONGDESC="A large variety of low-level system utilities that are necessary for a Linux system to function."
PKG_TOOLCHAIN="autotools"
PKG_BUILD_FLAGS="+pic:host"

UTILLINUX_CONFIG_DEFAULT="--disable-gtk-doc \
                          --disable-nls \
                          --disable-rpath \
                          --enable-tls \
                          --disable-all-programs \
                          --enable-chsh-only-listed \
                          --disable-bash-completion \
                          --disable-colors-default \
                          --disable-pylibmount \
                          --disable-pg-bell \
                          --disable-use-tty-group \
                          --disable-makeinstall-chown \
                          --disable-makeinstall-setuid \
                          --with-gnu-ld \
                          --without-selinux \
                          --without-audit \
                          --without-udev \
                          --without-ncurses \
                          --without-ncursesw \
                          --without-readline \
                          --without-slang \
                          --without-tinfo \
                          --without-utempter \
                          --without-util \
                          --without-libz \
                          --without-user \
                          --without-systemd \
                          --without-smack \
                          --without-python \
                          --without-systemdsystemunitdir"

PKG_CONFIGURE_OPTS_TARGET="${UTILLINUX_CONFIG_DEFAULT} \
                           --enable-libuuid \
                           --enable-libblkid \
                           --enable-libmount \
                           --enable-libsmartcols \
                           --enable-losetup \
                           --enable-fsck \
                           --enable-fstrim \
                           --enable-blkid \
                           --enable-blkdiscard \
                           --enable-schedutils \
                           --enable-lscpu \
                           --enable-fallocate"

if [ "${SWAP_SUPPORT}" = "yes" ]; then
  PKG_CONFIGURE_OPTS_TARGET+=" --enable-swapon"
fi

if [ "${SWAP_SUPPORT}" = "yes" ]; then
  PKG_CONFIGURE_OPTS_TARGET+=" --enable-zramctl"
fi

PKG_CONFIGURE_OPTS_HOST="--enable-shared \
                         --disable-static \
                         ${UTILLINUX_CONFIG_TARGET} \
                         --disable-makeinstall-chown \
                         --disable-makeinstall-setuid \
                         --enable-uuidgen \
                         --enable-rename \
                         --enable-libuuid"

PKG_CONFIGURE_OPTS_INIT="${UTILLINUX_CONFIG_DEFAULT} \
                         --enable-libblkid \
                         --enable-libmount \
                         --enable-fsck \
                         --enable-blkid"

if [ "${INITRAMFS_PARTED_SUPPORT}" = "yes" ]; then
  PKG_CONFIGURE_OPTS_INIT+=" --enable-mkfs --enable-libuuid --enable-btrfs"
fi

# The translations are off (--disable-nls), but po/ is still built, and with
# the build container's gettext its Makefile comes out without top_builddir
# ("No rule to make target '/config.status'"). Skip it.
post_configure_target() {
  # flock with -w (ports call `flock -w`; BusyBox's has no timeout) and
  # setsid with --fork/--wait (Cuphead's launcher; BusyBox's takes only -c).
  # 2.39 has no --enable-flock or --enable-setsid: --disable-all-programs
  # decides them, so the conditions are turned on in config.status and the
  # Makefile made again.
  for prog in FLOCK SETSID; do
    sed -i -e "s/^S\\[\"BUILD_${prog}_TRUE\"\\]=\"#\"/S[\"BUILD_${prog}_TRUE\"]=\"\"/" \
           -e "s/^S\\[\"BUILD_${prog}_FALSE\"\\]=\"\"/S[\"BUILD_${prog}_FALSE\"]=\"#\"/" config.status
  done
  ./config.status Makefile
  sed -i 's/^SUBDIRS = po /SUBDIRS = /' Makefile
}
post_configure_host() {
  sed -i 's/^SUBDIRS = po /SUBDIRS = /' Makefile
}

post_configure_init() {
  sed -i 's/^SUBDIRS = po /SUBDIRS = /' Makefile
}

post_makeinstall_target() {
  if [ "${SWAP_SUPPORT}" = "yes" ]; then
    mkdir -p ${INSTALL}/etc
      cat ${PKG_DIR}/config/swap.conf | \
        sed -e "s,@ZRAM_SWAP_SIZE@,${ZRAM_SWAP_SIZE},g" \
            -e "s,@SWAP_ENABLED_DEFAULT@,${SWAP_ENABLED_DEFAULT},g" \
            -e "s,@SWAP_FILE_SIZE@,${SWAP_FILE_SIZE},g" \
            -e "s,@SWAP_PRIORITY@,${SWAP_PRIORITY:-auto},g" \
            -e "s,@KSM_ENABLE@,${KSM_ENABLE:-auto},g" \
            -e "s,@ZRAM_COMPRESSION_ALGO@,${ZRAM_COMPRESSION_ALGO},g" \
            > ${INSTALL}/etc/swap.conf
  fi
}
