#!/usr/bin/env bash
# Seed the frame's collection from a folder of JPEG/PNG photos.
# Usage: FRAME_URL=http://homeassistant.local:5678 FRAME_TOKEN=... ./seed-frame.sh ~/Pictures/for-mom
# Convert HEIC first (macOS: sips -s format jpeg *.HEIC --out jpg/).
set -euo pipefail
: "${FRAME_URL:?set FRAME_URL}" "${FRAME_TOKEN:?set FRAME_TOKEN}"
shopt -s nullglob nocaseglob
for f in "${1:?folder}"/*.{jpg,jpeg,png}; do
  case "${f,,}" in *.png) ct=image/png ;; *) ct=image/jpeg ;; esac
  printf '%s: ' "$(basename "$f")"
  curl -sS --fail-with-body -X POST -H "X-Frame-Token: $FRAME_TOKEN" -H "Content-Type: $ct" \
    --data-binary @"$f" "$FRAME_URL/webhook/frame/upload"
  echo
done
