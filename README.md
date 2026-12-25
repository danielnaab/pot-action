# pot-action

GitHub Actions composite actions that run one pot command on a hosted runner with no Nix: pot phase 2, plan
step 8. pot keeps a copy of the run action in step with this one in `examples/pot-action/`, beside the release it
installs ([pot without Nix](https://github.com/danielnaab/pot/blob/main/docs/reference/release.md)).

This repository holds three things:

| Path | What |
|---|---|
| `action.yml` (`danielnaab/pot-action@REF`) | The run action: installs pot's release tarball, loads the root's closure image, runs one pot command. No Nix. |
| `export/` (`danielnaab/pot-action/export@REF`) | The export action: builds the ci root's export and image for the checkout's commit. Needs Nix. |
| `root/` | The ci root (machine `ci`, docker, no bindings, an empty grants file), shared by every GitHub consumer. |

The caller names only the command and the variables. What the run may reach is the ci root's policy and the
repository's own kits at that commit, never the workflow's.

## Export per commit

pot uses an export's kits only in a checkout of the tree they were built from, unchanged (untracked files
included) and with every submodule at its commit. Every commit of a repository whose flake sits at its top is a new
tree, so the export is built per commit, by a job with Nix in the consumer's own workflow, and carried to the run
job, which has no Nix, as an artifact. Keep it outside the checkout (`${{ runner.temp }}`): an export or image in the
workspace is an untracked file, and pot refuses.

```yaml
permissions:
  contents: read

jobs:
  pot-export:
    runs-on: ubuntu-24.04
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          persist-credentials: false
          submodules: recursive
      - uses: cachix/install-nix-action@3dc140bfc76c49fbd4dd958429132e3746bcb086 # v31.11.5
        with:
          install_url: https://releases.nixos.org/nix/nix-2.35.6/install
      - id: export
        uses: danielnaab/pot-action/export@SHA # v0.x.y
      - uses: actions/upload-artifact@cf430e030ddbb5b0abf93d22962f4752f3646cd9 # v7.0.2
        with:
          name: pot-export
          path: |
            ${{ steps.export.outputs.out }}/root.tar
            ${{ steps.export.outputs.out }}/image.tar
            ${{ steps.export.outputs.out }}/SHA256SUMS
          retention-days: 1
          if-no-files-found: error

  pot-check-kb:
    needs: pot-export
    runs-on: ubuntu-24.04
    steps:
      - run: if command -v nix || [ -e /nix ]; then exit 1; fi
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          persist-credentials: false
          submodules: recursive
      - uses: actions/download-artifact@9000827ccba6bdab643e8b6fd33ac0654aef8333 # v8.0.2
        with:
          name: pot-export
          path: ${{ runner.temp }}/pot-export
      - uses: danielnaab/pot-action@SHA # v0.x.y (the same SHA as the export's)
        with:
          export: ${{ runner.temp }}/pot-export
          pot-version: 0.15.2
          pot-sha256: 96f9048975d5965acacf22c42ef59593c27f625b080a52a49565ef8baf9ed7c8
          command: |
            check-kb
```

Pin both actions to one pot-action commit: its `root/` sets what the run may reach, and its `root/flake.lock` the
pot that builds the export, which `pot-version` must name (the run refuses another). This repository's
`.github/workflows/ci.yml` runs the same two jobs against a fixture repository (`tests/fixture/`, made a git
repository with one submodule by `tests/fixture.sh`).

### The artifact

`export.sh` writes into OUT (default `$RUNNER_TEMP/pot-export`), a new folder outside the checkout:

| Path | What |
|---|---|
| `root/` | The exported root (pot's `passthru.exportWith`), with `pot-version` beside pot's files |
| `root.tar` | The same folder as a tar: an artifact keeps no file modes, and the root's copies of `/bin/sh` and `env` must stay executable |
| `image.tar` | The root's closure image (`docker load -i`): hundreds of MB (the fixture's 442 MB, notebook-kit's 1.2 GB) |
| `SHA256SUMS` | `sha256sum` of `root.tar` and `image.tar` |

Upload `root.tar`, `image.tar` and `SHA256SUMS`. The run action, given `export`, checks both files against
`SHA256SUMS` (a corrupt or partial download; the sums travel with the files, so not a malicious builder) and
unpacks `root.tar` under `$RUNNER_TEMP`.

## The run action's inputs

| Input | Required | What |
|---|---|---|
| `command` | yes | pot's arguments, one per line (no shell splits them) |
| `variables` | no | `NAME=value` lines for pot's process only (a secret's value); pot passes on only those a kit asks for |
| `pot-version`, `pot-sha256` | yes | pot's release, and its tarball's sha256, pinned by the caller; the version must be the export's |
| `pot-url` | no | the tarball's URL (default: the release asset on github.com/danielnaab/pot) |
| `export` | no | pot-action/export's artifact, a folder holding `root.tar`, `image.tar` and `SHA256SUMS` |
| `root`, `image` | without `export` | the exported root (a folder) and its closure image (a file), outside the checkout |
| `working-directory` | no | where pot runs, the checkout (default `.`, the workspace) |
| `engine` | no | `docker` (default) or `podman` |

## The export action's inputs and outputs

| Input | Default | What |
|---|---|---|
| `directory` | `.` | the checkout to export (absolute, or relative to the workspace) |
| `flake-dir` | `.` | the repository's flake directory, as pot finds it, relative to the checkout |
| `out` | `$RUNNER_TEMP/pot-export` | a new folder outside the checkout |

Outputs: `out`, `root` (`OUT/root`), `image` (`OUT/image.tar`), `pot-version` (the root's pot) and `tree` (the flake
directory's tree the kits were built from).

`export.sh` refuses a checkout with changes or untracked files (naming them), a submodule off its commit (naming
it), and an OUT that exists or lies inside the checkout. It takes `tree = git rev-parse HEAD:DIR`, builds the
consumer's `path:…#packages.x86_64-linux.pot-kits` (or none, said once), builds the ci root's export with them and
streams the image, writes `SHA256SUMS` and prints the root's pot version. pot looks for a repo kit only above a
submodule (contract pot-kits/1), so export.sh says so when HEAD has no `.gitmodules`.

## The ci root

`root/flake.nix` takes `pot` (`github:danielnaab/pot/v0.15.2`, the release tarball's version) and nixpkgs following
pot's; `root/root.nix` calls `pot.lib.mkRoot` with the name `ci`, the docker engine (its program only satisfies
mkRoot: an exported run takes the engine from `POT_ENGINE_PROGRAM`) and the container backend, and nothing else: no
bindings (no credential, mcp or `nix`), no root kits, no tools beyond pot's standard set, no host paths. Its exports
name the machine `ci`. `lib.x86_64-linux.export { tree; kits; grants ? ./grants.json; }` returns `{ export; image; }`.
Every export carries `root/grants.json`, so the export's `grantsFile` is `./grants.json` inside it.

`root/grants.json` is empty: a command that requests nothing needs no grant (notebook-kit's commands request nothing).
For the first CI command that requests something, Daniel grants it on his workstation (Nix and docker present), in a
clean checkout of the consumer at the commit, with this repository at the pinned commit, for example:

```sh
cd ~/src/notebook-kit
~/src/pot-action/export/export.sh . /tmp/pot-export-notebook-kit
```

Run outside GitHub, export.sh prints the rest (local mode): `docker load -i OUT/image.tar`, then the release's
`bin/pot --root OUT/root grant` in the checkout, which prompts per kit and writes `OUT/root/grants.json` under
`machines.ci`; that file is copied to `root/grants.json` in a pot-action branch and merged. `--grants FILE` builds an
export that carries FILE instead, to try a grant before it is merged.

## What the run action does

1. **Install pot** (`install.sh`): downloads `pot-VERSION-SYSTEM.tar.gz` from the pot release (or `pot-url`), checks
   it against the caller's `pot-sha256` (never the release's own `.sha256`), unpacks it under `$RUNNER_TEMP`, and
   checks for `python3` 3.11 or later and `git`.
2. **Unpack the export** (`unpack.sh`, with `export`): checks `root.tar` and `image.tar` against `SHA256SUMS` and
   unpacks the root under `$RUNNER_TEMP`.
3. **Load the closure image** (`docker load`; no registry). pot checks the loaded image against the root's pin (its
   layers, no configuration, and under podman its ID) before every run.
4. **Run pot** (`run.sh`): refuses an export whose `pot-version` differs from the tarball's (an export without one is
   run, with a line saying it was not checked); names any change or untracked file in the checkout (pot then refuses
   the export's kits, saying only "its files differ"). The `variables` become variables of pot's process only (no
   `$GITHUB_ENV`, so no later step sees a secret), through a 0600 file in `$RUNNER_TEMP` removed once read; names are
   checked and `PATH`, `HOME` and `POT_*` refused. The `command` lines become pot's arguments one for one, with no
   shell splitting or expansion. The engine and git are resolved to absolute paths once and handed to pot
   (`POT_ENGINE_PROGRAM`, `POT_GIT_PROGRAM`), which never looks one up on `PATH`.

Every input reaches a script through `env:`, never by `${{ }}` in the script's text.

**docker is the default engine.** ubuntu-24.04's rootless podman 4.9.3 refused the runroot pot's tests give it
("longer than 50 characters", pot's CI, 2026-11), and bubblewrap can't run there (unprivileged user namespaces
are blocked).

## Trust

What a run may reach is set by `root/` and `root/grants.json`, which only Daniel merges, pinned by the consumer's
`uses:` SHA. A consumer's pull request can change its own kit's requests (pot then refuses until a grant covers
them), not the grants. It can change its own workflow, though, and point it at another root: GitHub runs a pull
request's own workflow, which is why `.github/**` is an authority path and the pull request's jobs carry no secrets
and a read-only token. The image's pin is checked by pot before every start, which catches a swapped or corrupted
image, not a malicious builder: the builder's integrity rests on the pinned pot-action commit (root, pot and nixpkgs
locked in `root/flake.lock`) and cache.nixos.org's substitutes.

## What is unverified

- **No GitHub run yet.** The composite wiring (`$GITHUB_ACTION_PATH`, `$GITHUB_OUTPUT`, the inputs' `env:`, the
  artifact round trip) is exercised first by this repository's CI.
- **A host without `/nix` at all.** The workstation runs below had no `nix` on `PATH`, but their `python3`, `git`
  and docker were Nix-built. The CI's run job asserts there is no `/nix`.
- **docker on the runner** gives the runner user root through the docker group; pot's container backend treats the
  engine as trusted, as it does on a host.

Exercised (2026-12-25) with pot v0.15.1, docker 27.5.1: the fixture's export (image 442 MB), then `install.sh` against the
v0.15.1 tarball (sha256 checked), `unpack.sh`, `docker load` and `run.sh … greet`, which printed greet's line; with an
untracked file, run.sh named it and pot refused the export's kits. `tests/run-tests.sh`: 22 passed.

Exercised (2026-12-06) on a NixOS workstation, docker 27.5.1: `export.sh` on a scratch clone of notebook-kit with
`inputs.pot` (v0.9.0) and `kit = own.kit` (46 s warm; image 1.2 GB), then, under `env -i` with a `PATH` of
`python3`, `git`, `sh`, coreutils, `tar`, `gzip` and docker only (no `nix`): `install.sh` against the v0.9.0
tarball, `unpack.sh`, `docker load`, and `run.sh … check-kb`, which printed the startup line `… container lacks
closure-store …` and check-kb's summary, the same as `nix run .#check-kb` (12 files, 108 links, 0 broken; 7 files
passing). An untracked file and a changed file were each named and refused (by export.sh, and by run.sh then pot);
an export of another pot version was refused. The fixture's export (15 s warm, image 463 MB) ran `greet` in a second
fixture clone. `tests/run-tests.sh`: 22 passed. `shellcheck` passes on every script.

Earlier (2026-12-01): the release's `bin/pot --root EXPORT hello` with no `nix` on `PATH`, under docker and rootless
podman ([pot without Nix](https://github.com/danielnaab/pot/blob/main/docs/reference/release.md#exercised-end-to-end));
in `python:3.12-alpine` with git added, no Nix: `install.sh` against the 0.8.0 tarball (a wrong sha256 refused, the
right one unpacked); `run.sh` with a stub `bin/pot`: the arguments arrived one for one (`triage *` unexpanded), a
value with spaces, quotes and `$(…)` arrived byte for byte and ran nothing, both files were removed, and bad names
(`PATH`, `1X`, `POT_POLICY`, a line with no `=`) were refused.

A variable's value can't hold a newline (one per line).

## License

Apache-2.0 ([LICENSE](LICENSE)).
