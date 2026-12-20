#!/usr/bin/env bats
# anfs hooks (home/.local/bin/anfs-hooks): core.hooksPath in the sources' repos, set and unset
# only where it pointed at the stowed hooks.
# Run: bats packages/dev/tests </dev/null

load helper

setup() {
  dev_setup
  mksource core >/dev/null
  mksource mine >/dev/null
  # core in the system list, mine only in yours
  printf 'sources:\n  core: {url: file://%s}\n' "$T/bare/core.git" > "$HOME/.config/anfs/system.yml"
  printf 'sources:\n  mine: {url: file://%s}\n' "$T/bare/mine.git" > "$HOME/.config/anfs/user.yml"
  HOOKDIR="$XDG_CONFIG_HOME/git/ppm-hooks"
  mkdir -p "$HOOKDIR"
  export GIT_CONFIG_GLOBAL="$HOME/.gitconfig" XDG_RUNTIME_DIR="$T/run" ANFSD_STATE_HOME="$T/anfsd"
}

hooks() { "$HOOKS" "$@"; }
hookspath() { git -C "$SOURCES/$1" config --local --get core.hooksPath || true; }

@test "install: the system list's repos, then --all adds yours; status says so" {
  run hooks install
  [ "$status" -eq 0 ]
  [ "$(hookspath core)" = "$HOOKDIR" ]
  [ -z "$(hookspath mine)" ]
  run hooks install --all
  [ "$(hookspath mine)" = "$HOOKDIR" ]
  run hooks status --all
  [[ "$output" == *"core"*"installed"* && "$output" == *"mine"*"installed"* ]]
}

@test "an inactive source is wired only by name, from either list; uninstall --all takes it out" {
  local s
  for s in lazy idle; do git clone -q "$(mkbare "$s")" "$SOURCES/$s"; done
  printf '  lazy: {url: file://%s, active: false}\n' "$T/bare/lazy.git" >> "$HOME/.config/anfs/system.yml"
  printf '  idle: {url: file://%s, active: false}\n' "$T/bare/idle.git" >> "$HOME/.config/anfs/user.yml"
  run hooks install --all
  [ "$status" -eq 0 ]
  [ "$(hookspath core)" = "$HOOKDIR" ]
  [ "$(hookspath mine)" = "$HOOKDIR" ]
  [ -z "$(hookspath lazy)" ]
  [ -z "$(hookspath idle)" ]
  run hooks install lazy idle
  [ "$(hookspath lazy)" = "$HOOKDIR" ]
  [ "$(hookspath idle)" = "$HOOKDIR" ]
  run hooks uninstall --all
  [ "$status" -eq 0 ]
  [ -z "$(hookspath lazy)" ]
  [ -z "$(hookspath idle)" ]
  [ -z "$(hookspath core)" ]
}

@test "the old .list files are still read until a host converts them" {
  rm "$HOME/.config/anfs/system.yml" "$HOME/.config/anfs/user.yml"
  printf 'file://%s  core\n' "$T/bare/core.git" > "$HOME/.config/anfs/system.list"
  printf 'file://%s  mine\n' "$T/bare/mine.git" > "$HOME/.config/anfs/user.list"
  run hooks install
  [ "$(hookspath core)" = "$HOOKDIR" ]
  [ -z "$(hookspath mine)" ]
  run hooks install --all
  [ "$(hookspath mine)" = "$HOOKDIR" ]
}

@test "a hooksPath of the repo's own is left alone, by install and by uninstall" {
  git -C "$SOURCES/core" config core.hooksPath /elsewhere
  run hooks install core mine
  [[ "$output" == *"leaving its own core.hooksPath alone"* ]]
  run hooks uninstall core mine
  [ "$(hookspath core)" = /elsewhere ]
  [ -z "$(hookspath mine)" ]
}

@test "its messages and usage read as anfs hooks" {
  run hooks bogus
  [ "$status" -eq 64 ]
  [[ "$output" == *"anfs hooks: unknown command 'bogus'"* ]]
  run hooks --help
  [[ "$output" == *"Usage: anfs hooks [FLAGS] <COMMAND>"* ]]
}

# The dev package installed from a source of your list: its stowed hook links into that source
devsource() {
  local src
  src=$(mksource devsrc)
  mkdir -p "$src/packages/dev/home/.config/git/ppm-hooks"
  echo '#!/bin/sh' > "$src/packages/dev/home/.config/git/ppm-hooks/pre-commit"
  if [[ "${1:-}" == folded ]]; then
    rmdir "$HOOKDIR"
    ln -s "../../.local/share/anfs/sources/devsrc/packages/dev/home/.config/git/ppm-hooks" "$HOOKDIR"
  else
    ln -s "$src/packages/dev/home/.config/git/ppm-hooks/pre-commit" "$HOOKDIR/pre-commit"
  fi
}

@test "install with no names: the dev package's own source too, not the rest of your list" {
  devsource
  run hooks install
  [ "$status" -eq 0 ]
  [ "$(hookspath core)" = "$HOOKDIR" ]
  [ "$(hookspath devsrc)" = "$HOOKDIR" ]
  [ -z "$(hookspath mine)" ]
  run hooks status
  [[ "$output" == *"devsrc"*"installed"* && "$output" != *"mine"* ]]
  run hooks install --all
  [ "$(hookspath mine)" = "$HOOKDIR" ]
}

@test "the dev package's source is found when stow folded the hook directory into a link" {
  devsource folded
  run hooks install
  [ "$status" -eq 0 ]
  [ "$(hookspath devsrc)" = "$HOOKDIR" ]
  [ -z "$(hookspath mine)" ]
}

@test "hooks stowed from outside the sources wire only the system list's" {
  mkdir -p "$T/elsewhere/packages/dev/home/.config/git/ppm-hooks"
  echo '#!/bin/sh' > "$T/elsewhere/packages/dev/home/.config/git/ppm-hooks/pre-commit"
  ln -s "$T/elsewhere/packages/dev/home/.config/git/ppm-hooks/pre-commit" "$HOOKDIR/pre-commit"
  run hooks install
  [ "$(hookspath core)" = "$HOOKDIR" ]
  [ -z "$(hookspath mine)" ]
}

# --- the hooks: every resource's manifest, and its version bumped at push time --------------
# A clone of a bare repo with one push, and its core.hooksPath at this checkout's hooks (never
# the stowed ones): the commits and pushes below run the hooks as a person's would.

PRECOMMIT_DIR() { echo "$DEV/home/.config/git/ppm-hooks"; }

# A repo at $T/r whose main is pushed, with a package, a container, a stack and an image, each
# at 0.1.0, plus files that are in no resource
hookrepo() {
  local url
  url=$(mkbare r)
  git clone -q "$url" "$T/r"
  R="$T/r"
  mkdir -p "$R/packages/p" "$R/containers/x" "$R/stacks/y" "$R/images/z" "$R/machines/m"
  echo 'version: 0.1.0' > "$R/packages/p/package.yml"
  echo 'services: {}' > "$R/containers/x/compose.yml"
  echo 'version: 0.1.0' > "$R/containers/x/container.yml"
  echo 'version: 0.1.0' > "$R/stacks/y/stack.yml"
  echo y > "$R/stacks/y/README.md"
  printf '# an image\nversion: 0.1.0\ndescription: z\n' > "$R/images/z/image.yml"
  printf '# a machine\nimage: z\n' > "$R/machines/m/machine.yml"
  echo notes > "$R/containers/README.md"
  echo 'default: {}' > "$R/machines/sizes.yml"
  git -C "$R" add -A
  git -C "$R" commit -q -m resources
  git -C "$R" push -q origin main
  git -C "$R" config core.hooksPath "$(PRECOMMIT_DIR)"
}

version_of() { sed -n 's/^version: *//p' "$R/$1"; }
in_head() { git -C "$R" show "HEAD:$1" | sed -n 's/^version: *//p'; }

in_remote() { git -C "$T/bare/r.git" show "main:$1" | sed -n 's/^version: *//p'; }

@test "pre-commit: a change to a resource leaves its version alone" {
  hookrepo
  echo a >> "$R/containers/x/compose.yml"
  echo x > "$R/packages/p/README.md"
  git -C "$R" add -A
  run git -C "$R" commit -q -m change
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ "$(in_head containers/x/container.yml)" = 0.1.0 ]
  [ "$(in_head packages/p/package.yml)" = 0.1.0 ]
}

@test "pre-push: bumps what the push changes in one commit, refuses, and the next push takes it" {
  hookrepo
  echo a >> "$R/containers/x/compose.yml"
  mkdir -p "$R/images/z/provision"; echo c > "$R/images/z/provision/10.sh"
  git -C "$R" add -A; git -C "$R" commit -q -m one
  echo x > "$R/packages/p/README.md"
  git -C "$R" add -A; git -C "$R" commit -q -m two
  run git -C "$R" push -q origin main
  [ "$status" -ne 0 ]
  [[ "$output" == *"containers/x — bumped to 0.1.1"* ]]
  [[ "$output" == *"error: bumped: push again"* ]]
  [ "$(git -C "$R" log -1 --format=%s)" = "versions: containers/x 0.1.1, images/z 0.1.1, p 0.1.1" ]
  [ "$(in_head stacks/y/stack.yml)" = 0.1.0 ]
  [ "$(in_remote containers/x/container.yml)" = 0.1.0 ]     # nothing went
  [ -z "$(git -C "$R" status --porcelain)" ]
  run git -C "$R" push -q origin main
  [ "$status" -eq 0 ]
  [ "$(in_remote containers/x/container.yml)" = 0.1.1 ]
  [ "$(in_remote packages/p/package.yml)" = 0.1.1 ]
  [ "$(git -C "$R" rev-parse HEAD)" = "$(git -C "$T/bare/r.git" rev-parse main)" ]
}

@test "pre-push: a version raised in the range, a new resource and files in no resource push as they are" {
  hookrepo
  echo a >> "$R/containers/x/compose.yml"
  echo 'version: 0.2.0' > "$R/containers/x/container.yml"
  mkdir -p "$R/packages/new"; echo 'version: 0.1.0' > "$R/packages/new/package.yml"
  echo more >> "$R/containers/README.md"
  echo 'x: {}' >> "$R/machines/sizes.yml"
  git -C "$R" add -A; git -C "$R" commit -q -m mixed
  run git -C "$R" push -q origin main
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ "$(in_remote containers/x/container.yml)" = 0.2.0 ]
  [ "$(in_remote packages/new/package.yml)" = 0.1.0 ]
}

@test "pre-push: other staged and unstaged work stays out of the bump commit" {
  hookrepo
  echo a >> "$R/stacks/y/README.md"
  git -C "$R" add -A; git -C "$R" commit -q -m y
  echo staged >> "$R/containers/x/compose.yml"; git -C "$R" add containers/x/compose.yml
  echo loose >> "$R/machines/sizes.yml"
  run git -C "$R" push -q origin main
  [ "$status" -ne 0 ]
  [ "$(git -C "$R" show --name-only --format= HEAD)" = stacks/y/stack.yml ]
  [ "$(git -C "$R" diff --cached --name-only)" = containers/x/compose.yml ]
  [ "$(git -C "$R" diff --name-only)" = machines/sizes.yml ]
}

@test "pre-push: a manifest with changes of its own is refused, nothing committed" {
  hookrepo
  echo a >> "$R/stacks/y/README.md"
  git -C "$R" add -A; git -C "$R" commit -q -m y
  echo 'description: y' >> "$R/stacks/y/stack.yml"
  before=$(git -C "$R" rev-parse HEAD)
  run git -C "$R" push -q origin main
  [ "$status" -ne 0 ]
  [[ "$output" == *"commit or stash them"*"stacks/y/stack.yml"* ]]
  [ "$(git -C "$R" rev-parse HEAD)" = "$before" ]
  [ "$(in_remote stacks/y/stack.yml)" = 0.1.0 ]
  # --no-verify skips it
  run git -C "$R" push -q --no-verify origin main
  [ "$status" -eq 0 ]
}

@test "pre-push: a new branch counts from the remote's main; a branch not checked out is refused" {
  hookrepo
  git -C "$R" fetch -q origin; git -C "$R" remote set-head origin main
  git -C "$R" checkout -q -b feat
  echo a >> "$R/stacks/y/README.md"
  git -C "$R" add -A; git -C "$R" commit -q -m y
  git -C "$R" checkout -q main
  run git -C "$R" push -q origin feat
  [ "$status" -ne 0 ]
  [[ "$output" == *"check each out and push it from there"*"feat: stacks/y"* ]]
  [ "$(git -C "$R" rev-parse main)" = "$(git -C "$T/bare/r.git" rev-parse main)" ]
  git -C "$R" checkout -q feat
  run git -C "$R" push -q origin feat
  [ "$status" -ne 0 ]
  [ "$(git -C "$R" log -1 --format=%s)" = "versions: stacks/y 0.1.1" ]
  run git -C "$R" push -q origin feat
  [ "$status" -eq 0 ]
  # a tag and a delete are never bumped
  git -C "$R" tag t1 HEAD~1
  run git -C "$R" push -q origin t1 :feat
  [ "$status" -eq 0 ]
}

@test "pre-push: main pushed with a bump before a rebase: the rebased work is bumped again" {
  hookrepo
  # another clone changes y and pushes it, bumped
  git clone -q "file://$T/bare/r.git" "$T/r2"
  git -C "$T/r2" config core.hooksPath "$(PRECOMMIT_DIR)"
  echo other >> "$T/r2/stacks/y/README.md"
  git -C "$T/r2" add -A; git -C "$T/r2" commit -q -m other
  git -C "$T/r2" push -q origin main 2>/dev/null || true
  git -C "$T/r2" push -q origin main
  [ "$(in_remote stacks/y/stack.yml)" = 0.1.1 ]
  # here: a change to y, rebased onto that
  echo mine > "$R/stacks/y/notes"
  git -C "$R" add -A; git -C "$R" commit -q -m mine
  git -C "$R" pull -q --rebase origin main
  run git -C "$R" push -q origin main
  [ "$status" -ne 0 ]
  [ "$(in_head stacks/y/stack.yml)" = 0.1.2 ]
  git -C "$R" push -q origin main
  [ "$(in_remote stacks/y/stack.yml)" = 0.1.2 ]
}

# A lockstep repo (core): release.yml at its root, every resource at the release's version
lockstep() {
  hookrepo
  local f
  for f in packages/p/package.yml containers/x/container.yml stacks/y/stack.yml images/z/image.yml; do
    sed -i.bak 's/^version: .*/version: 0.50.0/' "$R/$f" && rm "$R/$f.bak"
  done
  printf '# the release\nversion: 0.50.0\n' > "$R/release.yml"
  git -C "$R" add -A; git -C "$R" commit -q -m "release 0.50.0"
}

@test "pre-push, lockstep: the release goes as it is; the next push is X.(Y+1).0-dev.1, then dev.2" {
  lockstep
  run git -C "$R" push -q origin main     # the release commit: release.yml is new, versions raised
  [ "$status" -eq 0 ]
  [ "$(in_remote release.yml)" = 0.50.0 ]
  echo a >> "$R/containers/x/compose.yml"
  git -C "$R" add -A; git -C "$R" commit -q -m one
  run git -C "$R" push -q origin main
  [ "$status" -ne 0 ]
  [[ "$output" == *"release — bumped to 0.51.0-dev.1"* ]]
  [ "$(git -C "$R" log -1 --format=%s)" = "versions: release 0.51.0-dev.1, containers/x 0.51.0-dev.1" ]
  [ "$(in_head packages/p/package.yml)" = 0.50.0 ]       # unchanged: still the release's
  git -C "$R" push -q origin main
  [ "$(in_remote containers/x/container.yml)" = 0.51.0-dev.1 ]
  # the next push: release.yml and what changed take dev.2, a dev.1 one too
  echo b >> "$R/containers/x/compose.yml"; echo p > "$R/packages/p/README.md"
  git -C "$R" add -A; git -C "$R" commit -q -m two
  run git -C "$R" push -q origin main
  [ "$status" -ne 0 ]
  [ "$(git -C "$R" log -1 --format=%s)" = "versions: release 0.51.0-dev.2, containers/x 0.51.0-dev.2, p 0.51.0-dev.2" ]
  git -C "$R" push -q origin main
  [ "$(in_remote release.yml)" = 0.51.0-dev.2 ]
  [ "$(in_remote packages/p/package.yml)" = 0.51.0-dev.2 ]
  [ "$(in_remote stacks/y/stack.yml)" = 0.50.0 ]
}

@test "pre-push, lockstep: a change in no resource raises release.yml alone" {
  lockstep
  git -C "$R" push -q origin main
  echo more >> "$R/containers/README.md"
  git -C "$R" add -A; git -C "$R" commit -q -m docs
  run git -C "$R" push -q origin main
  [ "$status" -ne 0 ]
  [ "$(git -C "$R" log -1 --format=%s)" = "versions: release 0.51.0-dev.1" ]
  [ "$(git -C "$R" show --name-only --format= HEAD)" = release.yml ]
}

@test "pre-push, lockstep: release.yml raised by hand (a release) is kept; what is due takes its version" {
  lockstep
  git -C "$R" push -q origin main
  echo a >> "$R/stacks/y/README.md"; git -C "$R" add -A; git -C "$R" commit -q -m y
  git -C "$R" push -q origin main 2>/dev/null || true; git -C "$R" push -q origin main
  [ "$(in_remote release.yml)" = 0.51.0-dev.1 ]
  # the release manager sets 0.51.0 on release.yml and one resource, forgets another changed one
  sed -i.bak 's/^version: .*/version: 0.51.0/' "$R/release.yml" "$R/stacks/y/stack.yml"; rm "$R"/*.bak "$R"/stacks/y/*.bak
  echo c >> "$R/containers/x/compose.yml"
  git -C "$R" add -A; git -C "$R" commit -q -m "release 0.51.0"
  run git -C "$R" push -q origin main
  [ "$status" -ne 0 ]
  [ "$(git -C "$R" log -1 --format=%s)" = "versions: containers/x 0.51.0" ]
  run git -C "$R" push -q origin main
  [ "$status" -eq 0 ]
  [ "$(in_remote release.yml)" = 0.51.0 ]
}

@test "pre-push: a repo without release.yml (stack) keeps patch bumps; a -dev version there is left alone" {
  hookrepo
  echo 'version: 0.51.0-dev.1' > "$R/packages/p/package.yml"
  git -C "$R" add -A; git -C "$R" commit -q -m dev; git -C "$R" push -q origin main
  echo a >> "$R/containers/x/compose.yml"; echo p > "$R/packages/p/README.md"
  git -C "$R" add -A; git -C "$R" commit -q -m one
  run git -C "$R" push -q origin main
  [ "$status" -ne 0 ]
  [ "$(git -C "$R" log -1 --format=%s)" = "versions: containers/x 0.1.1" ]
  [ ! -e "$R/release.yml" ]
}

@test "pre-commit: a manifest deleted on its own fails the commit" {
  hookrepo
  git -C "$R" rm -q containers/x/container.yml
  run git -C "$R" commit -q -m drop
  [ "$status" -ne 0 ]
  [[ "$output" == *"every resource needs its manifest"*"containers/x/container.yml"* ]]
  git -C "$R" reset -q --hard
  git -C "$R" rm -q stacks/y/stack.yml
  run git -C "$R" commit -q -m drop
  [ "$status" -ne 0 ]
  [[ "$output" == *"stacks/y/stack.yml"* ]]
}

@test "pre-commit: a resource that predates its manifest fails any commit to a resource until it has one" {
  hookrepo
  # As if made before the hook: a container with no container.yml, committed without the hook
  mkdir -p "$R/containers/old"; echo 'services: {}' > "$R/containers/old/compose.yml"
  git -C "$R" add -A
  git -C "$R" -c core.hooksPath=/dev/null commit -q -m old
  echo e >> "$R/stacks/y/README.md"
  git -C "$R" add -A
  run git -C "$R" commit -q -m other
  [ "$status" -ne 0 ]
  [[ "$output" == *"containers/old/container.yml"* ]]
}

@test "pre-commit: a new resource gets its manifest at 0.1.0; one without a version gets one" {
  hookrepo
  mkdir -p "$R/containers/new" "$R/images/n" "$R/machines/images/o"
  echo 'services: {}' > "$R/containers/new/compose.yml"
  echo x > "$R/images/n/notes"
  echo x > "$R/machines/images/o/notes"
  echo 'cpus: 2' >> "$R/machines/m/machine.yml"
  git -C "$R" add -A
  run git -C "$R" commit -q -m new
  [ "$status" -eq 0 ]
  [ "$(in_head containers/new/container.yml)" = 0.1.0 ]
  [ "$(in_head images/n/image.yml)" = 0.1.0 ]
  # the old place of images (before core/pmm 0.15.0) is still an image's
  [ "$(in_head machines/images/o/image.yml)" = 0.1.0 ]
  [ ! -e "$R/machines/images/machine.yml" ]
  [ "$(in_head machines/m/machine.yml)" = 0.1.0 ]
  # after the file's opening comment
  [ "$(git -C "$R" show HEAD:machines/m/machine.yml | sed -n 2p)" = "version: 0.1.0" ]
}

@test "pre-commit: files in no resource are left alone; machines/images is not a machine" {
  hookrepo
  echo more >> "$R/containers/README.md"
  echo 'x: {}' >> "$R/machines/sizes.yml"
  git -C "$R" add -A
  run git -C "$R" commit -q -m docs
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ ! -e "$R/machines/images/machine.yml" ]
  [ ! -e "$R/containers/container.yml" ]
}

@test "pre-commit: a manifest that is not a YAML map fails (when yq is there)" {
  command -v yq >/dev/null || skip "no yq"
  hookrepo
  echo '- a list' > "$R/stacks/y/stack.yml"
  git -C "$R" add -A
  run git -C "$R" commit -q -m bad
  [ "$status" -ne 0 ]
  [[ "$output" == *"not a valid manifest"*"stacks/y/stack.yml (a YAML map)"* ]]
}

@test "pre-commit: a package's description is one line of text; a list or a block of lines fails" {
  command -v yq >/dev/null || skip "no yq"
  hookrepo
  printf 'version: 0.1.0\ndescription: What p is for\ncategories: [pde]\n' > "$R/packages/p/package.yml"
  git -C "$R" add -A
  run git -C "$R" commit -q -m good
  [ "$status" -eq 0 ]
  printf 'version: 0.1.0\ndescription: [a, b]\n' > "$R/packages/p/package.yml"
  git -C "$R" add -A
  run git -C "$R" commit -q -m list
  [ "$status" -ne 0 ]
  [[ "$output" == *"packages/p/package.yml (a YAML map; categories, if present, a list; description one line of text)"* ]]
  printf 'version: 0.1.0\ndescription: |\n  one\n  two\n' > "$R/packages/p/package.yml"
  git -C "$R" add -A
  run git -C "$R" commit -q -m block
  [ "$status" -ne 0 ]
}

@test "pre-commit: a shell snippet outside a band fails the commit; one in a band and .zshrc pass" {
  hookrepo
  mkdir -p "$R/packages/p/home/.config/zsh/20-tools" "$R/packages/p/home/.config/sh/30-ui"
  echo 'alias a=b' > "$R/packages/p/home/.config/zsh/20-tools/p.zsh"
  echo 'alias c=d' > "$R/packages/p/home/.config/sh/30-ui/p.sh"
  echo '# rc' > "$R/packages/p/home/.config/zsh/.zshrc"
  git -C "$R" add -A
  run git -C "$R" commit -q -m banded
  [ "$status" -eq 0 ]
  mkdir -p "$R/packages/p/home/.config/zsh/ssh" "$R/packages/p/home/.config/sh/20-tools/deep" \
    "$R/packages/p/home/.config/bash"
  echo 'x=1' > "$R/packages/p/home/.config/bash/p.bash"
  echo 'x=1' > "$R/packages/p/home/.config/zsh/ssh/p.zsh"
  echo 'x=1' > "$R/packages/p/home/.config/sh/20-tools/deep/p.sh"
  git -C "$R" add -A
  run git -C "$R" commit -q -m unbanded
  [ "$status" -ne 0 ]
  [[ "$output" == *"snippet goes in a band"* ]]
  [[ "$output" == *"packages/p/home/.config/bash/p.bash"* ]]
  [[ "$output" == *"packages/p/home/.config/zsh/ssh/p.zsh"* ]]
  [[ "$output" == *"packages/p/home/.config/sh/20-tools/deep/p.sh"* ]]
  [[ "$output" != *"20-tools/p.zsh"* ]]
  git -C "$R" rm -q --cached "packages/p/home/.config/bash/p.bash" "packages/p/home/.config/zsh/ssh/p.zsh" \
    "packages/p/home/.config/sh/20-tools/deep/p.sh"
  mkdir -p "$R/packages/p/home/.config/fish/conf.d"
  echo 'set x 1' > "$R/packages/p/home/.config/fish/conf.d/p.fish"
  git -C "$R" add "packages/p/home/.config/fish"
  run git -C "$R" commit -q -m fish
  [ "$status" -eq 0 ]
}

# --- layering: a repo with a .layering-allow at its root gets core's tests/layering.sh ----------
# The checker is this core's, linked where the hook looks for it (the core source), with a stack
# source of one package (zzwidget) beside it: its names and the fixed lists (opencode, claude).

layeringrepo() {
  hookrepo
  unset ANFS_SOURCES_HOME LAYERING_STACK
  [ -f "$CORE/tests/layering.sh" ] || skip "no tests/layering.sh in $CORE"
  mkdir -p "$SOURCES/core/tests" "$SOURCES/stack/packages/zzwidget" "$R/lib"
  ln -s "$CORE/tests/layering.sh" "$SOURCES/core/tests/layering.sh"
  printf '# debts\nlib/old.sh:opencode anfs-0000\n' > "$R/.layering-allow"
  echo 'opencode run' > "$R/lib/old.sh"
  git -C "$R" add -A
  git -C "$R" commit -q -m layering
}

@test "pre-commit, layering: a repo without .layering-allow is not checked" {
  hookrepo
  mkdir -p "$R/lib"
  echo 'opencode run' > "$R/lib/x.sh"
  git -C "$R" add -A
  run git -C "$R" commit -q -m harness
  [ "$status" -eq 0 ]
  [[ "$output" != *"layering"* ]]
}

@test "pre-commit, layering: a new name in a staged file is refused, saying what and how to proceed" {
  layeringrepo
  printf 'claude -p hi\nzzwidget up\n' > "$R/lib/x.sh"
  echo 'opencode again' >> "$R/lib/old.sh"
  git -C "$R" add -A
  run git -C "$R" commit -q -m harness
  [ "$status" -ne 0 ]
  [[ "$output" == *"lib/x.sh:1 names claude"* && "$output" == *"lib/x.sh:2 names zzwidget"* ]]
  [[ "$output" != *"old.sh"* ]]
  [[ "$output" == *"Define a contract in core"* && "$output" == *"<path>:<term> <item-id>"* ]]
  [[ "$output" == *"commit refused"* ]]
  [ "$(git -C "$R" log -1 --format=%s)" = layering ]
}

@test "pre-commit, layering: an allow line with it commits; only staged files' entries can be stale" {
  layeringrepo
  echo 'lib/gone.sh:pi anfs-0000' >> "$R/.layering-allow"
  git -C "$R" add -A
  run git -C "$R" commit -q -m stale
  [ "$status" -eq 0 ]
  [[ "$output" == *"no longer match"*"lib/gone.sh:pi"* ]]  # .layering-allow staged: all of it
  echo 'echo fine' > "$R/lib/y.sh"
  git -C "$R" add -A
  run git -C "$R" commit -q -m clean
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  echo 'claude -p hi' > "$R/lib/x.sh"
  echo 'lib/x.sh:claude anfs-0000' >> "$R/.layering-allow"
  git -C "$R" add -A
  run git -C "$R" commit -q -m allowed
  [ "$status" -eq 0 ]
}

@test "pre-commit, layering: anfs.layering warn commits with the finding, off skips; unknown refuses" {
  layeringrepo
  echo 'claude -p hi' > "$R/lib/x.sh"
  git -C "$R" add -A
  run git -C "$R" -c anfs.layering=warn commit -q -m warned
  [ "$status" -eq 0 ]
  [[ "$output" == *"lib/x.sh:1 names claude"* && "$output" == *"committing anyway"* ]]
  echo 'opencode run' > "$R/lib/z.sh"
  git -C "$R" add -A
  git -C "$R" config anfs.layering off
  run git -C "$R" commit -q -m off
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  echo 'codex run' > "$R/lib/w.sh"
  git -C "$R" add -A
  git -C "$R" config anfs.layering maybe
  run git -C "$R" commit -q -m unknown
  [ "$status" -ne 0 ]
  [[ "$output" == *"not refuse, warn or off"* && "$output" == *"names codex"* ]]
}

@test "pre-commit, layering: the repo's own tests/layering.sh (core) first; anfs.layeringCheck; none: a note" {
  layeringrepo
  mkdir -p "$R/tests" "$T/bin"
  printf '#!/usr/bin/env bash\necho "own checker" >&2; exit 1\n' > "$R/tests/layering.sh"
  echo 'echo fine' > "$R/lib/y.sh"
  git -C "$R" add lib/y.sh
  run git -C "$R" commit -q -m own
  [ "$status" -ne 0 ]
  [[ "$output" == *"own checker"* ]]
  rm -r "$R/tests"
  printf '#!/usr/bin/env bash\necho "set checker $*" >&2\n' > "$T/bin/check"
  run git -C "$R" -c anfs.layeringCheck="$T/bin/check" commit -q -m set
  [ "$status" -eq 0 ]
  [[ "$output" == *"set checker --cached $R -- :(literal)lib/y.sh"* ]]
  rm "$SOURCES/core/tests/layering.sh"
  echo 'claude -p hi' > "$R/lib/x.sh"
  git -C "$R" add -A
  run git -C "$R" commit -q -m absent
  [ "$status" -eq 0 ]
  [[ "$output" == *"layering: core's checker"*"not found: not checked"* ]]
}
