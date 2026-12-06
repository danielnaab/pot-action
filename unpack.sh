#!/bin/sh
# pot-action, step 2 when the caller gives `export`: unpack the artifact pot-action/export wrote.
#   unpack.sh EXPORT DEST
# EXPORT is a folder holding root.tar, image.tar and SHA256SUMS (export.sh's, through an artifact, which keeps no
# file modes: hence root.tar). Checks both files against SHA256SUMS (a corrupt or partial download, not a malicious
# builder: the sums travel with the files), unpacks root.tar into DEST, a new folder, and prints
# `root=DEST/root` and `image=EXPORT/image.tar`, for $GITHUB_OUTPUT.
set -eu

[ "$#" -eq 2 ] || { echo "usage: unpack.sh EXPORT DEST" >&2; exit 2; }
export=$1 dest=$2

[ -f "$export/SHA256SUMS" ] || { echo "pot-action: $export has no SHA256SUMS (pot-action/export's artifact: root.tar, image.tar, SHA256SUMS)" >&2; exit 1; }
for f in root.tar image.tar; do
  grep -qE "^[0-9a-f]{64}  $f\$" "$export/SHA256SUMS" || { echo "pot-action: $export/SHA256SUMS names no $f" >&2; exit 1; }
done
(cd "$export" && sha256sum --check --strict --quiet SHA256SUMS) >&2 \
  || { echo "pot-action: $export: root.tar or image.tar differs from SHA256SUMS" >&2; exit 1; }
if [ -e "$dest" ] || [ -L "$dest" ]; then echo "pot-action: $dest exists: give a new folder" >&2; exit 1; fi
mkdir -p "$dest"
tar -xf "$export/root.tar" -C "$dest" --no-same-owner
[ -f "$dest/root/root.json" ] || { echo "pot-action: $export/root.tar holds no root/root.json" >&2; exit 1; }
echo "root=$dest/root"
echo "image=$export/image.tar"
