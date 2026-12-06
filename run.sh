#!/bin/sh
# pot-action, step 3: run one pot command under an exported root (docs/reference/release.md).
#   run.sh POT_HOME ROOT ENGINE VARIABLES_FILE COMMAND_FILE
# VARIABLES_FILE: one NAME=value per line (blank lines ignored); each becomes a variable of pot's process only, never
# of a later step, and pot passes on only those a kit asks for. COMMAND_FILE: pot's arguments, one per line (blank lines ignored),
# so no word is split or expanded by a shell. Both files are removed once read.
set -eu

[ "$#" -eq 5 ] || { echo "usage: run.sh POT_HOME ROOT ENGINE VARIABLES_FILE COMMAND_FILE" >&2; exit 2; }
home=$1 root=$2 engine=$3 vars=$4 cmdfile=$5

case "$engine" in
  docker | podman) ;;
  *) echo "pot-action: engine is docker or podman (not '$engine')" >&2; exit 2;;
esac
# the engine at an absolute path, for the exported root: pot never runs one it finds on PATH, so the action resolves
# it once, here, from the runner's own PATH
enginepath=$(command -v "$engine") || { echo "pot-action: $engine is missing" >&2; exit 1; }

# the variables: names checked, values kept byte for byte (but the newline that ends each line)
while IFS= read -r line || [ -n "$line" ]; do
  [ -n "$line" ] || continue
  name=${line%%=*}
  [ "$name" != "$line" ] || { echo "pot-action: a line of variables is not NAME=value" >&2; exit 2; }
  case "$name" in
    "" | [0-9]* | *[!A-Za-z0-9_]*) echo "pot-action: '$name' is not a variable name" >&2; exit 2;;
    POT_* | PATH | HOME) echo "pot-action: variables may not set $name" >&2; exit 2;;
  esac
  export "$name=${line#*=}"
done < "$vars"
rm -f "$vars"

# pot's arguments, one per line, as positional parameters (no splitting or globbing)
set --
while IFS= read -r arg || [ -n "$arg" ]; do
  [ -n "$arg" ] || continue
  set -- "$@" "$arg"
done < "$cmdfile"
rm -f "$cmdfile"
[ "$#" -gt 0 ] || { echo "pot-action: command is empty" >&2; exit 2; }

[ -d "$root" ] || { echo "pot-action: root '$root' is not a folder (an exported root, built where Nix is)" >&2; exit 1; }
[ -x "$home/bin/pot" ] || { echo "pot-action: $home has no bin/pot: this pot release predates runs without Nix (docs/reference/release.md)" >&2; exit 1; }
# the export's pot against the tarball's: an export is read by the pot it was built with (pot-action/export writes
# ROOT/pot-version from the root's pot input); another release may read it otherwise
have=$(sed -n 's/^VERSION = "\([^"]*\)".*/\1/p' "$home/lib/pot/pot.py" 2>/dev/null | head -n 1)
[ -n "$have" ] || { echo "pot-action: $home/lib/pot/pot.py names no VERSION" >&2; exit 1; }
if [ -f "$root/pot-version" ]; then
  want=$(head -n 1 "$root/pot-version")
  [ "$want" = "$have" ] || { echo "pot-action: the export was built with pot $want, and pot-version installs pot $have: give pot-version $want (and its sha256), or export with a root on pot $have" >&2; exit 1; }
else
  echo "pot-action: $root has no pot-version (not pot-action/export's): its pot is not checked against pot $have" >&2
fi
# git at an absolute path too: bin/pot runs no program it finds on PATH
gitpath=$(command -v git) || { echo "pot-action: git is missing" >&2; exit 1; }
# pot uses an export's kits only in a checkout of the tree they were built from, unchanged, and says only "its files
# differ": name what differs here, and leave the refusal to pot (which knows the flake directory)
if changes=$("$gitpath" status --porcelain=v1 -uall --ignore-submodules=none 2>/dev/null) && [ -n "$changes" ]; then
  echo "pot-action: the checkout differs from its commit (pot refuses an export's kits for a changed flake directory):" >&2
  printf '%s\n' "$changes" | sed 's/^/  /' >&2
fi
unset POT_HOME POT_ROOT POT_ENGINE   # the action step's, not pot's
POT_ENGINE_PROGRAM=$enginepath POT_GIT_PROGRAM=$gitpath exec "$home/bin/pot" --root "$root" "$@"
