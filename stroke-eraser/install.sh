#!/bin/sh
# Install the stroke eraser. Run ON THE DEVICE as root from this folder (deploy.sh in the
# repo root does that). Needs xovi + qt-resource-rebuilder. Restarts the reMarkable UI if
# xovi is running.
#
# Two parts: stroke-eraser-pen (systemd service that records the Marker's path) and
# the xochitl patch (menu entry + erasing).
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
UNIT=stroke-eraser-pen.service
QRR=/home/root/xovi/exthome/qt-resource-rebuilder

[ -d "$QRR" ] || { echo "qt-resource-rebuilder (xovi) not found."; exit 1; }
[ -x "$HERE/stroke-eraser-pen" ] || chmod +x "$HERE/stroke-eraser-pen" 2>/dev/null || true
"$HERE/stroke-eraser-pen" --help >/dev/null 2>&1 || { echo "stroke-eraser-pen doesn't run on this device (needs aarch64; run ./build.sh)."; exit 1; }

# 1. Binary + state folder (the eraser mode is saved there)
mkdir -p /home/root/bin /home/root/.local/share/stroke-eraser
systemctl stop "$UNIT" 2>/dev/null || true
cp "$HERE/stroke-eraser-pen" /home/root/bin/stroke-eraser-pen.new
chmod +x /home/root/bin/stroke-eraser-pen.new
mv /home/root/bin/stroke-eraser-pen.new /home/root/bin/stroke-eraser-pen

# 2. systemd service on the real rootfs (on newer OS versions /etc is a RAM overlay)
UNIT_TEXT="[Unit]
Description=Records the Marker's path for the stroke eraser
After=xochitl.service

[Service]
Type=simple
ExecStart=/home/root/bin/stroke-eraser-pen
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target"
ROOT=/tmp/rootfs-stroke-eraser
mkdir -p "$ROOT"
mount -o remount,rw /
mount --bind / "$ROOT"
printf '%s\n' "$UNIT_TEXT" > "$ROOT/etc/systemd/system/$UNIT"
mkdir -p "$ROOT/etc/systemd/system/multi-user.target.wants"
ln -sf "/etc/systemd/system/$UNIT" "$ROOT/etc/systemd/system/multi-user.target.wants/$UNIT"
sync; umount "$ROOT"; rmdir "$ROOT"
mount -o remount,ro / 2>/dev/null || true
# A running /etc overlay doesn't see files added underneath it: add them for this boot.
printf '%s\n' "$UNIT_TEXT" > "/etc/systemd/system/$UNIT"
ln -sf "/etc/systemd/system/$UNIT" "/etc/systemd/system/multi-user.target.wants/$UNIT"
systemctl daemon-reload
systemctl restart "$UNIT"

# 3. xochitl patch
if ! cmp -s "$HERE/stroke-eraser.qmd" "$QRR/stroke-eraser.qmd"; then
    cp "$HERE/stroke-eraser.qmd" "$QRR/"
    if [ -f /etc/systemd/system/xochitl.service.d/00-xovi.conf ]; then
        echo "Restarting the reMarkable UI to load the patch..."
        systemctl reset-failed xochitl 2>/dev/null || true
        systemctl restart xochitl
    else
        echo "xovi is not running right now: the patch loads the next time you start xovi."
    fi
fi

sleep 1
if systemctl is-active --quiet "$UNIT"; then
    echo "Installed. Eraser menu > Stroke eraser (third eraser type)."
else
    echo "stroke-eraser-pen failed to start:"; journalctl -u "$UNIT" -n 10 --no-pager; exit 1
fi
