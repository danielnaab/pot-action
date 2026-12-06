#!/usr/bin/env bash
# fixture.sh DEST: tests/fixture/ as a git repository at DEST (a new folder), one commit, with one submodule, dep/
# (pot looks for a repo kit only in a repository with submodules: the flake directory is the nearest flake.nix
# above one, contract pot-kits/1). Every commit is made with fixed names and dates, so the export job and the run
# job make the same trees and the same submodule commit on two machines (pot checks the tree, not the commit).
set -euo pipefail
[ "$#" -eq 1 ] || { echo "usage: fixture.sh DEST" >&2; exit 2; }
dest=$1
if [ -e "$dest" ] || [ -L "$dest" ]; then echo "fixture.sh: $dest exists" >&2; exit 1; fi
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
export GIT_AUTHOR_NAME=pot-action GIT_AUTHOR_EMAIL=pot-action@example.invalid GIT_AUTHOR_DATE="2026-12-06T00:00:00Z"
export GIT_COMMITTER_NAME=pot-action GIT_COMMITTER_EMAIL=pot-action@example.invalid GIT_COMMITTER_DATE="2026-12-06T00:00:00Z"
g() { git -c commit.gpgsign=false -c init.defaultBranch=main -c advice.addEmbeddedRepo=false "$@"; }

mkdir -p "$dest/dep"
cp "$here/fixture/flake.nix" "$here/fixture/flake.lock" "$here/fixture/README.md" "$dest/"
chmod 644 "$dest/flake.nix" "$dest/flake.lock" "$dest/README.md"
printf 'dep\n' > "$dest/dep/README.md"
(cd "$dest/dep" && g init -q . && g add README.md && g commit -q -m "pot-action fixture dep")
cd "$dest"
printf '[submodule "dep"]\n\tpath = dep\n\turl = https://example.invalid/pot-action-fixture-dep.git\n' > .gitmodules
g init -q .
g add flake.nix flake.lock README.md .gitmodules dep
g submodule --quiet init
g commit -q -m "pot-action fixture"
echo "fixture.sh: $dest (commit $(git rev-parse HEAD), tree $(git rev-parse HEAD:), dep $(git -C dep rev-parse HEAD))"
