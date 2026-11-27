#!/bin/sh
# Remove the stroke eraser. Run ON THE DEVICE as root.
# Restarts the reMarkable UI if xovi is running (to unload the patch).
UNIT=stroke-eraser-pen.service
QRR=/home/root/xovi/exthome/qt-resource-rebuilder

systemctl disable --now "$UNIT" 2>/dev/null
rm -f "/etc/systemd/system/$UNIT" "/etc/systemd/system/multi-user.target.wants/$UNIT"
ROOT=/tmp/rootfs-stroke-eraser
mkdir -p "$ROOT"
mount -o remount,rw / && mount --bind / "$ROOT" && {
    rm -f "$ROOT/etc/systemd/system/$UNIT" "$ROOT/etc/systemd/system/multi-user.target.wants/$UNIT"
    sync; umount "$ROOT"
}
rmdir "$ROOT" 2>/dev/null
mount -o remount,ro / 2>/dev/null
systemctl daemon-reload

rm -f /home/root/bin/stroke-eraser-pen
rm -rf /home/root/.local/share/stroke-eraser /tmp/stroke-eraser

if [ -f "$QRR/stroke-eraser.qmd" ]; then
    rm -f "$QRR/stroke-eraser.qmd"
    if [ -f /etc/systemd/system/xochitl.service.d/00-xovi.conf ]; then
        systemctl reset-failed xochitl 2>/dev/null
        systemctl restart xochitl
    fi
fi
echo "Removed."
