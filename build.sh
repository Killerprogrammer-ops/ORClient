#!/usr/bin/env bash
# ORClient build helper for Arch Linux + Theos
#
#   ./build.sh package            -> builds .deb into ./packages
#   ./build.sh install 10.0.0.5   -> builds and installs over SSH
#
set -euo pipefail

: "${THEOS:=$HOME/theos}"
export THEOS

if [ ! -d "$THEOS" ]; then
	echo "THEOS not found at $THEOS"
	echo "Install it with:"
	echo "  bash -c \"\$(curl -fsSL https://raw.githubusercontent.com/theos/theos/master/bin/install-theos)\""
	exit 1
fi

cmd="${1:-package}"

case "$cmd" in
	clean)
		make clean
		;;
	package)
		make clean
		make package FINALPACKAGE=1
		echo ""
		echo "Built:"
		ls -1 packages/*.deb
		;;
	install)
		ip="${2:-}"
		if [ -z "$ip" ]; then echo "usage: ./build.sh install <device-ip>"; exit 1; fi
		make package install FINALPACKAGE=1 THEOS_DEVICE_IP="$ip" THEOS_DEVICE_PORT=22
		;;
	*)
		echo "usage: ./build.sh [clean|package|install <ip>]"
		exit 1
		;;
esac
