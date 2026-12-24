#!/usr/bin/env bats
# core's git hook runner (lib/anfs/git-hooks), anfs/core's pieces (lib/anfs.d/anfs/hooks:
# pre-commit's manifests, bands, layering and ownership; pre-push's patch bumps, asked for) and anfs hook
# (this package's home/.local/bin/anfs-hook: wiring a repo's own core.hooksPath). Local repos and bare remotes
# in a temp HOME with the XDG variables inside it; no network.
# Run: timeout 300 bats packages/dev/tests/hooks.bats </dev/null (core: helper.bash's dev_core_dir)

load helper

unset ANFS_WORK ANFS_WORK_SAID  # a person's ANFS_WORK never reaches a test (lib/anfs/work.sh)
# nor a run's (anfsd), nor an agent harness's: AI_AGENT, and every variable under the prefixes
# ANFS_TEST_UNSET names (space-separated: configuration, which the harness's package exports)
unset ANFS_RUN ANFS_AS ANFS_ACTOR ANFS_SPACE ANFS_EVENT_SPOOL AI_AGENT $(for _p in ${ANFS_TEST_UNSET:-}; do compgen -v "$_p"; done)

setup() {
  CORE=$(dev_core_dir) || skip "no core checkout (set ANFS_CORE_DIR)"
  T=$(cd "$BATS_TEST_TMPDIR" && pwd -P)
  export HOME="$T/home"
  export XDG_CONFIG_HOME="$HOME/.config" XDG_DATA_HOME="$HOME/.local/share"
  export XDG_STATE_HOME="$HOME/.local/state" XDG_CACHE_HOME="$HOME/.cache"
  unset ANFS_CONFIG_HOME ANFS_DATA_HOME ANFS_CACHE_HOME ANFS_STATE_HOME ANFS_JSON ANFS_HOOKS_REPOS ANFS_HOOKS_PIECES
  export ANFS_LOG=off ANFS_EVENT_LOG=off ANFS_TABLE=tsv GIT_CONFIG_NOSYSTEM=1
  export GIT_AUTHOR_NAME=tester GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=tester GIT_COMMITTER_EMAIL=t@t
  [[ "$HOME" == "$T"/* ]] || return 1
  SOURCES="$HOME/.local/share/anfs/sources"
  mkdir -p "$HOME/.local/lib/anfs.d" "$HOME/.local/bin" "$HOME/.config/anfs" "$SOURCES"
  export ANFS_LIB="$(cd "$CORE/distro/lib/anfs" && pwd)"
  ln -s "$CORE/packages/core/home/.local/lib/anfs.d/anfs" "$HOME/.local/lib/anfs.d/anfs"
  printf 'organizations: {}\n' > "$HOME/.config/anfs/machine.yml"
  HOOKS="$(cd "$BATS_TEST_DIRNAME/../home/.local/bin" && pwd -P)/anfs-hook"
  RUNNER="$ANFS_LIB/git-hooks"
  git init -q -b main "$T/r"
  cd "$T/r"
}

hooks() { "$HOOKS" "$@"; }

# A bare remote for ~/r, pushed
remote() {
  git init -q --bare -b main "$T/remote.git"
  git remote add origin "$T/remote.git"
  git push -q origin main
}

commit() {
  local msg="$1"
  shift
  while [[ $# -ge 2 ]]; do mkdir -p "$(dirname "$1")"; printf '%b' "$2" > "$1"; git add -- "$1"; shift 2; done
  git commit -q -m "$msg"
}

@test "anfs hook: install sets the repo's own core.hooksPath (never the global one), status, uninstall" {
  run hooks install
  [ "$status" -eq 64 ]
  [[ "$output" == *"name the repos"* ]]
  ln -s "$T/r" "$SOURCES/mine"
  run hooks install mine
  [ "$status" -eq 0 ]
  [ "$(git config --local core.hooksPath)" = "$RUNNER" ]
  run git config --global --get core.hooksPath
  [ "$status" -ne 0 ]
  run hooks status mine
  [ "$output" = "mine	~/.local/share/anfs/sources/mine	wired" ]
  # a repo with a hooksPath of its own is left alone
  git init -q "$T/own"; git -C "$T/own" config core.hooksPath .husky
  export ANFS_HOOKS_REPOS="$T/own"
  run hooks install
  [[ "$output" == *"own"*"skipped"*"of its own"* ]]
  [ "$(git -C "$T/own" config core.hooksPath)" = .husky ]
  run hooks uninstall mine "$T/own"
  run git config --local --get core.hooksPath
  [ "$status" -ne 0 ]
  [ "$(git -C "$T/own" config core.hooksPath)" = .husky ]
}

@test "anfs hook: a source by its id or a label one organisation alone has; a runner where core no longer is: missing, moved" {
  mkdir -p "$SOURCES/acme" "$SOURCES/beta"
  git init -q "$SOURCES/acme/kernel"
  git init -q "$SOURCES/acme/tools"; git init -q "$SOURCES/beta/tools"
  # core's runner where core was before it moved (sources/core, anfs-mku3m): not there
  git -C "$SOURCES/acme/kernel" config core.hooksPath "$SOURCES/core/distro/lib/anfs/git-hooks"
  run hooks status acme/kernel
  [ "$output" = "acme/kernel	~/.local/share/anfs/sources/acme/kernel	missing: $SOURCES/core/distro/lib/anfs/git-hooks" ]
  run hooks status kernel
  [ "$output" = "kernel	~/.local/share/anfs/sources/acme/kernel	missing: $SOURCES/core/distro/lib/anfs/git-hooks" ]
  run hooks install acme/kernel
  [ "$status" -eq 0 ]
  [[ "$output" == *"acme/kernel"*"moved"*"(not there)"* ]] || { echo "$output"; false; }
  [ "$(git -C "$SOURCES/acme/kernel" config core.hooksPath)" = "$RUNNER" ]
  # a label two organisations have is named by its id
  run hooks install tools
  [ "$status" -eq 64 ]
  [[ "$output" == *"more than one organisation"*"<org>/tools"* ]]
  hooks install beta/tools >/dev/null
  [ "$(git -C "$SOURCES/beta/tools" config core.hooksPath)" = "$RUNNER" ]
  run hooks __complete install ""
  [[ "$output" == *acme/kernel*beta/tools* ]]
}

@test "anfs hook: with the runner's fixed place there (anfs/core's link), install wires it, and moves a checkout's runner to it" {
  mkdir -p "$HOME/.local/lib"; ln -s "$RUNNER" "$HOME/.local/lib/anfs-git-hooks"
  mkdir -p "$SOURCES/acme"
  git init -q "$SOURCES/acme/kernel"; git init -q "$SOURCES/acme/app"
  git -C "$SOURCES/acme/kernel" config core.hooksPath "$RUNNER"
  run hooks status acme/kernel
  [ "$output" = "acme/kernel	~/.local/share/anfs/sources/acme/kernel	another runner: $RUNNER" ]
  run hooks install acme/kernel acme/app
  [ "$status" -eq 0 ]
  [[ "$output" == *"acme/kernel"*"moved"*"~/.local/lib/anfs-git-hooks"* ]] || { echo "$output"; false; }
  [ "$(git -C "$SOURCES/acme/kernel" config core.hooksPath)" = "$HOME/.local/lib/anfs-git-hooks" ]
  [ "$(git -C "$SOURCES/acme/app" config core.hooksPath)" = "$HOME/.local/lib/anfs-git-hooks" ]
  run hooks status acme/kernel
  [ "$output" = "acme/kernel	~/.local/share/anfs/sources/acme/kernel	wired" ]
  # a commit runs the hooks through the link
  mkdir -p "$HOME/.local/lib/anfs.d/zz/hooks"
  printf '#!/bin/sh\necho zz >> "%s/ran"\n' "$T" > "$HOME/.local/lib/anfs.d/zz/hooks/pre-commit"
  chmod +x "$HOME/.local/lib/anfs.d/zz/hooks/pre-commit"
  git -C "$SOURCES/acme/app" commit -q --allow-empty -m x
  [ "$(cat "$T/ran")" = zz ]
}

@test "the runner: the repo's own hook first, then every package's piece; one turned off; the first failure is git's" {
  git config core.hooksPath "$RUNNER"
  mkdir -p "$HOME/.local/lib/anfs.d/zz/hooks" .git/hooks
  printf '#!/bin/sh\necho own >> "%s/ran"\n' "$T" > .git/hooks/pre-commit
  printf '#!/bin/sh\necho zz >> "%s/ran"\n[ ! -e "%s/fail" ]\n' "$T" "$T" > "$HOME/.local/lib/anfs.d/zz/hooks/pre-commit"
  chmod +x .git/hooks/pre-commit "$HOME/.local/lib/anfs.d/zz/hooks/pre-commit"
  commit a a.txt 'a\n'
  [ "$(tr '\n' ' ' < "$T/ran")" = "own zz " ]
  touch "$T/fail"
  echo b > b.txt; git add b.txt
  run git commit -q -m b
  [ "$status" -ne 0 ]
  git -c anfs.hook.zz=off commit -q -m b
}

@test "pre-commit: a new resource gets its manifest; one deleted on its own is refused; anfs.manifests off" {
  git config core.hooksPath "$RUNNER"
  commit y packages/y/y.sh 'y\n'
  [ "$(git show HEAD:packages/y/package.yml)" = "version: 0.1.0" ]
  commit z images/z/provision.sh 'z\n'
  [ "$(git show HEAD:images/z/image.yml)" = "version: 0.1.0" ]
  git rm -q packages/y/package.yml
  run git commit -q -m gone
  [ "$status" -ne 0 ]
  [[ "$output" == *"missing:"*"packages/y/package.yml"* ]]
  git -c anfs.manifests=off commit -q -m gone
}

@test "pre-commit: a shell snippet outside a band is refused" {
  git config core.hooksPath "$RUNNER"
  commit p packages/p/package.yml 'version: 0.1.0\n'
  mkdir -p packages/p/home/.config/sh
  echo x > packages/p/home/.config/sh/p.sh; git add packages/p/home/.config/sh/p.sh
  run git commit -q -m p
  [ "$status" -ne 0 ]
  [[ "$output" == *"a snippet goes in a band"* ]]
}

@test "pre-commit: the layering check where the repo declares it, refuse or warn" {
  git config core.hooksPath "$RUNNER"
  printf '#!/usr/bin/env bash\necho "layering: names a thing it must not" >&2\nexit 1\n' > "$T/check"
  git config anfs.layeringCheck "$T/check"
  commit a a.txt 'a\n'           # no .layering-allow: not checked
  : > .layering-allow
  echo b > b.txt
  git add .layering-allow b.txt
  run git commit -q -m b
  [ "$status" -ne 0 ]
  [[ "$output" == *"names a thing"*"commit refused"* ]]
  git -c anfs.layering=warn commit -q -m b
}

@test "pre-commit: the ownership check where the repo declares it, on the staged files; refuse or warn" {
  git config core.hooksPath "$RUNNER"
  printf '#!/usr/bin/env bash\necho "$*" >> "%s/args"\necho "ownership: reads what zz keeps" >&2\nexit 1\n' "$T" > "$T/check"
  git config anfs.ownershipCheck "$T/check"
  commit a a.txt 'a\n'           # no .ownership-allow: not checked
  [ ! -e "$T/args" ]
  # the allowlist staged: the whole index is checked (no paths)
  : > .ownership-allow; echo a2 > a.txt; git add .ownership-allow a.txt
  run git commit -q -m allow
  [ "$status" -ne 0 ]
  [ "$(cat "$T/args")" = "--cached $T/r" ]
  git -c anfs.ownership=warn commit -q -m allow
  : > "$T/args"
  echo b > b.txt; git add b.txt
  run git commit -q -m b
  [ "$status" -ne 0 ]
  [[ "$output" == *"reads what zz keeps"*"ownership: commit refused"* ]]
  [ "$(cat "$T/args")" = "--cached $T/r -- :(literal)b.txt" ]
  git -c anfs.ownership=off commit -q -m b
}

@test "pre-commit: core's own checkers, found from the library the hook loaded (no anfs.*Check), pass a clean commit" {
  git config core.hooksPath "$RUNNER"
  # what core's tests/ownership.sh reads: the declarations of this repo and of core only
  export OWNERSHIP_DECLARED="$CORE"
  : > .ownership-allow; printf '# none\n' > .layering-allow; echo c > c.txt
  git add .ownership-allow .layering-allow c.txt
  run git commit -q -m c
  [ "$status" -eq 0 ]
  [[ "$output" != *"not found"* ]] || { echo "$output"; false; }
  [ "$(git log -1 --format=%s)" = c ]
  # the core checker it ran is the library's checkout's: a broken copy at the old sources/core is never read
  mkdir -p "$SOURCES/core/tests"; printf 'exit 1\n' > "$SOURCES/core/tests/ownership.sh"
  commit d d.txt 'd\n'
  [ "$(git log -1 --format=%s)" = d ]
}

@test "pre-push: no bump unless asked; anfs.bump patch bumps what changed, refuses, and the push again goes" {
  git config core.hooksPath "$RUNNER"
  commit start packages/x/package.yml 'version: 0.1.0\n'
  remote
  commit x packages/x/x.sh 'x\n'
  git push -q origin main
  [ "$(git show HEAD:packages/x/package.yml)" = "version: 0.1.0" ]
  git config anfs.bump patch
  commit y packages/x/y.sh 'y\n'
  run git push origin main
  [ "$status" -ne 0 ]
  [[ "$output" == *"bumped: push again"* ]]
  [ "$(git log -1 --format=%s)" = "versions: x 0.1.1" ]
  git push -q origin main
  [ "$(git --git-dir="$T/remote.git" show main:packages/x/package.yml)" = "version: 0.1.1" ]
}
