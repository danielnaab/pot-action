#!/usr/bin/env bash
# pot-action's script tests: run.sh, unpack.sh and export.sh's refusals, with stub programs and no Nix (export.sh
# meets a stub nix that fails, so a check that lets a bad checkout through shows). The end-to-end run, with Nix and
# docker, is CI's (.github/workflows/ci.yml, e2e-*).
#   tests/run-tests.sh
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
base=$(realpath -m -- "${TMPDIR:-/tmp}")
work=$(mktemp -d "$base/pot-action-tests.XXXXXX")
cleanup() {
  case "$work" in "$base"/pot-action-tests.*) rm -rf -- "$work" ;; *) echo "not removing $work" >&2 ;; esac
}
trap cleanup EXIT

pass=0 fail=0
ok() { pass=$((pass + 1)); echo "ok - $1"; }
nok() { fail=$((fail + 1)); echo "not ok - $1"; sed 's/^/    /' "$work/out" >&2 || true; }
# expect NAME STATUS PATTERN CMD...: CMD exits with STATUS and its output (stdout and stderr) matches PATTERN
expect() {
  local name=$1 want=$2 pat=$3 got=0
  shift 3
  "$@" > "$work/out" 2>&1 || got=$?
  if [ "$got" = "$want" ] && grep -qE -- "$pat" "$work/out"; then ok "$name"; else echo "    exit $got, want $want; pattern $pat"; nok "$name"; fi
}

# ---- stubs: docker (the engine run.sh resolves) and a nix that must not be reached by a refused export
bin="$work/bin"
mkdir -p "$bin"
printf '#!/bin/sh\necho docker "$@"\n' > "$bin/docker"
printf '#!/bin/sh\necho "nix reached: $*" >&2\nexit 3\n' > "$bin/nix"
chmod +x "$bin/docker" "$bin/nix"
PATH="$bin:$PATH"
export PATH

# ---- run.sh: the export's pot version against the tarball's
home="$work/pot-0.9.0-x86_64-linux"
mkdir -p "$home/bin" "$home/lib/pot"
printf 'VERSION = "0.9.0"\n' > "$home/lib/pot/pot.py"
printf '#!/bin/sh\nprintf "arg:%%s\\n" "$@"\n' > "$home/bin/pot"
chmod +x "$home/bin/pot"
run() {   # run ROOT VERSION|-: run.sh with one argument, check-kb, and no variables
  local root=$1
  mkdir -p "$root"
  if [ "$2" != - ]; then printf '%s\n' "$2" > "$root/pot-version"; fi
  printf '' > "$work/vars"
  printf 'check-kb\n' > "$work/cmd"
  "$here/run.sh" "$home" "$root" docker "$work/vars" "$work/cmd"
}
expect "run.sh: an export of the tarball's version runs" 0 '^arg:check-kb$' run "$work/r1" 0.9.0
expect "run.sh: the root is passed to bin/pot" 0 "^arg:$work/r1\$" run "$work/r1" 0.9.0
expect "run.sh: an export of another version is refused, naming both" 1 'pot 0\.8\.0.*0\.9\.0' run "$work/r2" 0.8.0
expect "run.sh: no pot-version is said, and runs" 0 'no pot-version' run "$work/r3" -
mkdir -p "$work/co" && (cd "$work/co" && git init -q . && printf 'x\n' > stray.txt)
runin() { (cd "$work/co" && run "$@"); }
expect "run.sh: a checkout's untracked file is named before pot runs" 0 '^  \?\? stray\.txt$' runin "$work/r4" 0.9.0

# ---- unpack.sh: the artifact's root.tar and image.tar, checked against SHA256SUMS
mkart() {   # mkart DIR: an artifact folder as export.sh writes it
  local d=$1
  mkdir -p "$d/src/root/store/x/bin"
  printf 'x' > "$d/src/root/root.json"
  printf '#!/bin/sh\n' > "$d/src/root/store/x/bin/sh"
  chmod +x "$d/src/root/store/x/bin/sh"
  tar -C "$d/src" -cf "$d/root.tar" root
  printf 'image' > "$d/image.tar"
  (cd "$d" && sha256sum root.tar image.tar > SHA256SUMS)
}
mkart "$work/a1"
expect "unpack.sh: a whole artifact unpacks" 0 "^root=$work/d1/root\$" "$here/unpack.sh" "$work/a1" "$work/d1"
cp "$work/out" "$work/unpacked"
if [ -x "$work/d1/root/store/x/bin/sh" ]; then ok "unpack.sh: file modes kept"; else nok "unpack.sh: file modes kept"; fi
expect "unpack.sh: the image is named" 0 "^image=$work/a1/image.tar\$" cat "$work/unpacked"
mkart "$work/a2"
printf 'other' > "$work/a2/image.tar"
expect "unpack.sh: a changed image is refused" 1 'image.tar' "$here/unpack.sh" "$work/a2" "$work/d2"
mkart "$work/a3"
(cd "$work/a3" && sha256sum image.tar > SHA256SUMS)
expect "unpack.sh: a SHA256SUMS without root.tar is refused" 1 'root.tar' "$here/unpack.sh" "$work/a3" "$work/d3"
mkdir -p "$work/a4"
expect "unpack.sh: no SHA256SUMS is refused" 1 'SHA256SUMS' "$here/unpack.sh" "$work/a4" "$work/d4"
mkart "$work/a5"
mkdir -p "$work/d5"
expect "unpack.sh: an existing destination is refused" 1 'exists' "$here/unpack.sh" "$work/a5" "$work/d5"

# ---- export.sh: what it refuses before Nix
g() { git -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false -c protocol.file.allow=always "$@"; }
repo() {   # repo DIR: a committed checkout with a flake.nix
  mkdir -p "$1"
  (cd "$1" && g init -q -b main . && printf '{ outputs = _: { }; }\n' > flake.nix && printf 'a\n' > README.md \
    && g add . && g commit -q -m init)
}
exp() { (cd "$1" && shift && "$here/export/export.sh" "$@"); }
repo "$work/c1"
expect "export.sh: a clean checkout reaches nix" 3 'nix reached' exp "$work/c1" . "$work/o1"
printf 'new\n' > "$work/c1/untracked.txt"
expect "export.sh: an untracked file is refused by name" 1 'untracked\.txt' exp "$work/c1" . "$work/o2"
rm -f -- "$work/c1/untracked.txt"
printf 'b\n' >> "$work/c1/README.md"
expect "export.sh: a changed file is refused by name" 1 ' M README\.md' exp "$work/c1" . "$work/o3"
(cd "$work/c1" && g checkout -q -- README.md)
mkdir -p "$work/o4"
expect "export.sh: an existing OUT is refused" 1 'exists' exp "$work/c1" . "$work/o4"
expect "export.sh: OUT inside the checkout is refused" 1 'inside the checkout' exp "$work/c1" . "$work/c1/.pot"
expect "export.sh: a flake directory without flake.nix is refused" 1 'sub/flake.nix is missing' exp "$work/c1" sub "$work/o5"
expect "export.sh: a folder outside the repository is refused" 1 'inside the repository' exp "$work/c1" ../x "$work/o6"
repo "$work/sub"
(cd "$work/c1" && g submodule -q add "$work/sub" mod && g commit -q -m sub)
expect "export.sh: a checkout with a submodule at its commit reaches nix" 3 'nix reached' exp "$work/c1" . "$work/o7"
(cd "$work/c1/mod" && printf 'c\n' > c && g add c && g commit -q -m c)
expect "export.sh: a submodule off its commit is refused by name" 1 'mod' exp "$work/c1" . "$work/o8"
expect "export.sh: a bad argument list prints usage" 2 'usage' "$here/export/export.sh" onlyone

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
