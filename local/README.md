# local/

Files in this directory are **ours only** — they are never proposed upstream.

Everything here is committed to this fork's `main`, because `main` is the build
this machine actually runs. Branches are for experiments and are never installed.

## The rules

1. `main` = latest upstream + our work. Updated by **merge**, never by
   `gh repo sync` or `git reset`, because those discard our commits.

       git fetch https://github.com/lucannez64/darling-lol.git main
       git merge FETCH_HEAD
       git push origin main

2. Build and install only from `main`. Check first:

       git rev-parse --abbrev-ref HEAD

3. To see everything we hold that upstream does not, fetch first — a URL cannot
   be used inside a revision range:

       git fetch https://github.com/lucannez64/darling-lol.git main
       git log --oneline FETCH_HEAD..HEAD

   Anything that gets contributed and merged upstream disappears from that list
   on its own, so it needs no manual bookkeeping.

   The invariant to check after every update — this must be 0, we are never
   behind:

       git rev-list --count HEAD..FETCH_HEAD

4. Commit subject prefixes:

   - `local:` — never intended for upstream (personal setup, this directory)
   - `area:` / `fix:` / `perf:` — contribution candidates, upstream convention

5. To contribute something, branch from **upstream's tip**, not from `main`, or
   the pull request will carry our local-only commits with it:

       git fetch https://github.com/lucannez64/darling-lol.git main
       git checkout -b fix/something FETCH_HEAD

## Contents

- `launch-lol.sh` — desktop launcher. Boots a fresh runtime inside a transient
  user scope with `MemorySwapMax=0`, sets region/locale and the in-game client
  behaviour, then calls upstream's `scripts/run.sh`. It patches nothing.
  Installed as `~/.local/bin/darling-lol-launch`; both `.desktop` entries point
  at this path.
