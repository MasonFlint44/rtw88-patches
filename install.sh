#!/bin/bash
# Installs the patched rtw88 driver with DKMS, for this and future kernels.
#   sudo ./install.sh             install or update
#   sudo ./install.sh uninstall   go back to Ubuntu's driver
# Either takes effect at the next restart.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
name=rtw88-patches
version=$(sed -n 's/^PACKAGE_VERSION="\(.*\)"/\1/p' "$here/dkms.conf")
hooks="/etc/kernel/postinst.d/zz-$name /etc/kernel/header_postinst.d/zz-$name"

remove() {
	local dir old
	for dir in /usr/src/$name-*/; do
		[ -d "$dir" ] || continue
		old=$(basename "$dir"); old=${old#"$name-"}
		if [ -d "/var/lib/dkms/$name/$old" ]; then
			dkms remove "$name/$old" --all
		fi
		rm -rf "/usr/src/$name-$old"
	done
	# shellcheck disable=SC2086
	rm -f $hooks /usr/local/sbin/$name
}

[ "$(id -u)" = 0 ] || { echo "Run it with sudo."; exit 1; }

case ${1:-install} in
install)
	if ! command -v dkms > /dev/null; then
		echo "DKMS is needed: sudo apt install dkms"; exit 1
	fi
	if ! [ -e "/lib/modules/$(uname -r)/build/Makefile" ]; then
		echo "The headers of this kernel are needed: sudo apt install linux-headers-$(uname -r)"; exit 1
	fi
	remove
	src=/usr/src/$name-$version
	mkdir -p "$src"
	cp -r "$here"/{Kbuild,LICENSES,README.md,dkms,dkms.conf,rtw88} "$src"
	find "$src" \( -name '*.o' -o -name '*.ko' -o -name '*.mod' -o -name '*.mod.c' -o -name '.*.cmd' \) -delete
	chown -R root:root "$src"
	chmod 755 "$src"/dkms/{check-kernel,rtw88-patches,kernel-hook}
	install -m 755 "$here/dkms/rtw88-patches" /usr/local/sbin/$name
	for hook in $hooks; do
		[ -d "$(dirname "$hook")" ] && install -m 755 "$here/dkms/kernel-hook" "$hook"
	done
	dkms add "$name/$version"
	for dir in /lib/modules/*/; do
		[ -d "$dir/kernel" ] && $name update "$(basename "$dir")"
	done
	echo
	$name status
	echo "Restart to use it." ;;
uninstall)
	remove
	echo "Ubuntu's driver is used from the next restart." ;;
*)
	echo "usage: sudo $0 [install|uninstall]"; exit 1 ;;
esac
