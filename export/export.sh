#!/usr/bin/env bash
# pot-action/export: build the ci root's export (root/) for this checkout's commit, where Nix is.
#   export.sh [--grants FILE] DIR OUT
# Run in a git checkout. DIR is the repository's flake directory, as pot finds it (`.` for the top). OUT is a new
# folder outside the checkout; export.sh writes:
#   OUT/root/       the exported root, for the pot release's `bin/pot --root OUT/root` (and `pot grant`)
#   OUT/root.tar    the same folder as a tar, for an artifact (an artifact keeps no file modes; the root's
#                   store/ copies of /bin/sh and env must stay executable)
#   OUT/image.tar   its closure image, for `docker load -i`
#   OUT/SHA256SUMS  sha256sum of root.tar and image.tar
# pot uses the export's kits only in a checkout of this commit's tree, unchanged (untracked files included), with
# every submodule at its commit, so export.sh refuses anything else, naming what differs. --grants FILE carries
# FILE as the export's grants.json in place of the root's (to try a grant before it is merged into root/).
# On GitHub ($GITHUB_OUTPUT set) it writes the step's outputs; elsewhere (local mode) it prints the lines that load
# the image and run `pot grant` against the export.
set -euo pipefail

usage="usage: export.sh [--grants FILE] DIR OUT"
die() { echo "pot-action/export: $*" >&2; exit 1; }
system=x86_64-linux
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
rootflake="path:$(cd "$here/../root" && pwd)"

grants=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --grants)
      [ "$#" -ge 2 ] || { echo "$usage" >&2; exit 2; }
      grants=$(realpath -e -- "$2") || die "--grants $2: no such file"
      shift 2 ;;
    -h | --help) echo "$usage"; exit 0 ;;
    --) shift; break ;;
    -*) echo "$usage" >&2; exit 2 ;;
    *) break ;;
  esac
done
[ "$#" -eq 2 ] || { echo "$usage" >&2; exit 2; }
dir=$1
out=$(realpath -m -- "$2")

[ "$(uname -s)-$(uname -m)" = Linux-x86_64 ] || die "the ci root is $system's (this is $(uname -s) $(uname -m))"
top=$(git rev-parse --show-toplevel 2>/dev/null) || die "$PWD is not in a git checkout"
top=$(realpath -e -- "$top")
case "$out/" in "$top"/*) die "$out is inside the checkout ($top): give a folder outside it (\$RUNNER_TEMP/pot-export)" ;; esac
if [ -e "$out" ] || [ -L "$out" ]; then die "$out exists: give a new folder"; fi

cd "$top"
rel=${dir#./}
rel=${rel%/}
[ "$rel" != . ] || rel=""
case "/$rel/" in */../*) die "$dir: give a folder inside the repository" ;; esac
[ -f "${rel:-.}/flake.nix" ] || die "${rel:-.}/flake.nix is missing"

# what pot checks before it uses the export's kits (core/pot.py exported_kit): no changes, untracked files
# included; submodules at their commits; then the flake directory's tree
changes=$(git status --porcelain=v1 -uall --ignore-submodules=none -- "${rel:-.}")
if [ -n "$changes" ]; then
  printf '%s\n' "$changes" | sed 's/^/  /' >&2
  die "${rel:-.} has changes (above): export from a clean checkout of a commit"
fi
offcommit=$(git submodule status --recursive -- "${rel:-.}" | grep '^[^ ]' || true)
if [ -n "$offcommit" ]; then
  printf '%s\n' "$offcommit" | sed 's/^/  /' >&2
  die "a submodule under ${rel:-.} is not at its commit (above): git submodule update --init --recursive"
fi
commit=$(git rev-parse --verify HEAD)
tree=$(git rev-parse --verify --quiet "HEAD:$rel") || die "HEAD has no ${rel:-.}"

# pot looks for a repo kit only beside a submodule (contract pot-kits/1: the nearest flake.nix above one)
git cat-file -e HEAD:.gitmodules 2>/dev/null \
  || echo "pot-action/export: HEAD has no .gitmodules, so pot finds no repo kit here (it looks for one only above a submodule)" >&2

nixf=(--extra-experimental-features "nix-command flakes")
command -v nix >/dev/null || die "nix is missing: the export is built where Nix is"

# the repository's kits, as pot builds them on a host with Nix (path:, no lock file written)
flake="path:$top${rel:+/$rel}"
kits=""
has=$(nix "${nixf[@]}" eval --json --no-write-lock-file "$flake#packages" \
  --apply "ps: (ps.\"$system\" or { }) ? pot-kits")
if [ "$has" = true ]; then
  kits=$(nix "${nixf[@]}" build --no-link --print-out-paths --no-write-lock-file \
    "$flake#packages.$system.pot-kits" | tail -n 1)
else
  echo "pot-action/export: ${rel:-.} has no packages.$system.pot-kits: the export has no repo kit" >&2
fi

build() {
  nix "${nixf[@]}" build --impure --no-link --print-out-paths -f "$here/export.nix" "$1" \
    --argstr rootFlake "$rootflake" --argstr tree "$tree" --argstr kits "$kits" --argstr grants "$grants" \
    | tail -n 1
}
export_out=$(build export)
image=$(build image)

mkdir -p "$out"
cp -r "$export_out" "$out/root"
chmod -R u+w "$out/root"
tar --sort=name --owner=0 --group=0 --numeric-owner --mtime=@0 -C "$out" -cf "$out/root.tar" root
"$image" > "$out/image.tar"
(cd "$out" && sha256sum root.tar image.tar > SHA256SUMS)

version=$(cat "$out/root/pot-version")
ref=$(sed -n 's/.*"ref": *"\([^"]*\)".*/\1/p' "$out/root/image.json" | head -n 1)
echo "pot-action/export: pot $version (the root's; the run's pot-version must be $version)"
echo "pot-action/export: $out (commit $commit, ${rel:-.} tree $tree, kits ${kits:-none}," \
  "grants ${grants:-root/grants.json}, image $ref, $(du -h "$out/image.tar" | cut -f1))"

if [ -n "${GITHUB_OUTPUT:-}" ]; then
  {
    echo "out=$out"
    echo "root=$out/root"
    echo "image=$out/image.tar"
    echo "pot-version=$version"
    echo "tree=$tree"
  } >> "$GITHUB_OUTPUT"
else
  cat <<EOT
pot-action/export: local mode. To load the image and grant this commit's kits as the machine "ci":
  docker load -i $out/image.tar
  cd $top${rel:+/$rel}
  POT_ENGINE_PROGRAM=\$(command -v docker) POT_GIT_PROGRAM=\$(command -v git) ~/pot-$version-$system/bin/pot --root $out/root grant
then copy $out/root/grants.json to root/grants.json in a pot-action branch.
EOT
fi
