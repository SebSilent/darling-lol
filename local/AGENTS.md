# Fork rules — read before running any git or install command here

This checkout is **not** a clone of `lucannez64/darling-lol`. It is a working
fork (`SebSilent/darling-lol`) that is always **ahead of** upstream: upstream
changes plus our own, some of which will never be contributed.

`origin` points at the fork. There is deliberately **no upstream remote**;
upstream is fetched by URL when needed.

## The one rule that destroys work

**Never `gh repo sync`, `git reset --hard <upstream>`, or rebase `main` onto
upstream.** All three make our `main` equal upstream's and **delete our commits**,
because our `main` can no longer fast-forward once it holds anything of ours.

Update by merge only:

```sh
git fetch https://github.com/lucannez64/darling-lol.git main
git merge FETCH_HEAD
git push origin main
```

## Build and install

- `main` is **the build**. Install only from `main`. Confirm first:
  `git rev-parse --abbrev-ref HEAD`
- Experiment branches hold **no builds**. Never install from one.
- Keep exactly one build tree (`build/darling-src`). Do not create parallel
  checkouts or leave divergent compiled output around.
- After changing a patch-applied source file, resplice it into `patches/` with
  `python3 scripts/patchkit.py resplice <component> <file> --write --sync-manifest`,
  then `python3 scripts/patchkit.py verify`. Never hand-edit `patches/*.patch`
  hunk headers.
- `scripts/update.sh` runs `sudo -n` in its non-verbose path, and piping it
  breaks the `sudo` password prompt. When the privileged step fails, run it
  directly instead:
  `sudo cmake --install build/darling-src/build`, then
  `sudo env RCODESIGN="$HOME/.local/bin/rcodesign" sh tools/sign-darling-runtime.sh --sdk --quiet`,
  then record the stamps with `build/runtime/tools/darling-install-stamp.py` and
  `build/runtime/tools/sdk-sign-stamp.py`.

## Contributing

Branch from **upstream's tip**, never from `main` — otherwise the pull request
carries our local-only commits with it:

```sh
git fetch https://github.com/lucannez64/darling-lol.git main
git checkout -b fix/something FETCH_HEAD
git commit -s ...                       # DCO sign-off is required by CONTRIBUTING.md
git push origin fix/something
gh pr create --repo lucannez64/darling-lol --head SebSilent:fix/something
```

Before opening a PR, run the checks CONTRIBUTING.md asks for:
`scripts/patchkit.py verify`, `scripts/validate.py`,
`python3 -m unittest discover -s tests -p 'test_*.py'`, and for patch changes
`scripts/prepare.py --check-only --source build/darling-src`.

## Keeping track of what is ours

No manual bookkeeping needed. After fetching upstream:

```sh
git log --oneline FETCH_HEAD..HEAD       # everything upstream does not have
git rev-list --count HEAD..FETCH_HEAD    # must be 0: we are never behind
```

Anything we contribute and that gets merged upstream drops out of the first list
on its own.

Commit subject prefixes:

- `local:` — never intended for upstream (personal setup, this directory)
- `area:` / `fix:` / `perf:` — contribution candidates, upstream's convention

## Scope

Upstream's `AGENTS.md` and `CONTRIBUTING.md` still apply to anything we propose
back: compatibility scope only, no DRM, anti-cheat, authentication or telemetry
circumvention, no Riot files, DCO sign-off on every commit.

## The `vanguard` branch

A staging branch that feeds `main`. Findings, experiments and work-in-progress
land there first, get merged into `main` (the build), and only then do we decide
what is worth a pull request upstream. It is not a build source: install from
`main`, never from `vanguard`.

## Contents of this directory

- `launch-lol.sh` — desktop launcher. Boots a fresh runtime inside a transient
  user scope with `MemorySwapMax=0`, sets region, locale, the idle-stop interval
  and in-game client behaviour, then calls upstream's `scripts/run.sh`. It
  patches nothing. Both `.desktop` entries point at this path.
- `VANGUARD.md` — everything established about Riot's macOS anti-cheat (`mvg`):
  its capabilities, what it does not inspect, the actual penalty payload, the
  confirmed environment gaps, and **the false lead** (OpenSSL/GLib/libffi strings
  mistaken for detection probes) so it is not re-chased.
- `archive/` — `git format-patch` of commits dropped by a `reset --hard`. They
  target `patches/xnu.patch` and `patches/darling.patch`, which no longer exist
  since upstream split the large patches into per-PR series, so re-applying means
  re-landing the hunks into the right series file and resplicing, not cherry-pick.
