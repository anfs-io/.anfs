# Shared setup for the dev package's suites: an isolated HOME whose sources are clones of local
# bare repos (file://, no network), and the core the commands run against.
#
# The dev package's commands source lib/anfs from ~/.local/lib/anfs, as every tool does. In the
# test HOME that is a link to a core checkout: $ANFS_CORE_DIR when set, else the core beside this
# one (a job's layout: ~/work/<job>/{kernel,anfs}), else the installed source (sources/anfs/kernel).

# not <command> [args...]: succeeds when the command fails. A bare `! command` fails a test only as
# its last line (bash's errexit ignores a negated command); a call to not fails it anywhere.
not() { ! "$@"; }

dev_core_dir() {
  local here="$BATS_TEST_DIRNAME/../../.." d
  for d in "${ANFS_CORE_DIR:-}" "$here/../kernel" "${XDG_DATA_HOME:-$HOME/.local/share}/anfs/sources/anfs/kernel"; do
    [[ -n "$d" && -f "$d/distro/lib/anfs/cli.sh" ]] && { (cd "$d" && pwd -P); return 0; }
  done
  return 1
}

dev_setup() {
  CORE=$(dev_core_dir) || skip "no core checkout (set ANFS_CORE_DIR)"
  DEV="$(cd "$BATS_TEST_DIRNAME/.." && pwd -P)"
  T=$(cd "$BATS_TEST_TMPDIR" && pwd -P)
  export HOME="$T/home"
  export XDG_CONFIG_HOME="$HOME/.config" XDG_DATA_HOME="$HOME/.local/share"
  export XDG_STATE_HOME="$HOME/.local/state" XDG_CACHE_HOME="$HOME/.cache"
  unset ANFS_CONFIG_HOME ANFS_DATA_HOME ANFS_CACHE_HOME ANFS_STATE_HOME ANFS_JSON ANFS_ISO_HOME
  unset WSM_CONFIG_HOME WSM_DATA_HOME WSM_STATE_HOME WSM_CACHE_HOME WSM_SPACES_HOME
  unset ANFS_WORK_JOB ANFS_WORK_NUMBER ROUNDTRIP_SRC_ROOT PMM_SOCK_DIR PMM_SSH_PORT_BASE
  unset ANFS_WORK ANFS_WORK_SAID  # a person's ANFS_WORK never reaches a test (lib/anfs/work.sh)
  export ANFS_LOG=off ANFS_TABLE=tsv GIT_CONFIG_NOSYSTEM=1
  export GIT_AUTHOR_NAME=tester GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=tester GIT_COMMITTER_EMAIL=t@t
  export ANFS_WORK_HOME="$T/work" ANFS_WORK_TMP="$T/tmp"
  SOURCES="$HOME/.local/share/anfs/sources"
  mkdir -p "$HOME/.local/lib" "$HOME/.local/bin" "$HOME/.config/anfs" "$SOURCES" "$T/bare" "$T/seed"
  ln -s "$CORE/distro/lib/anfs" "$HOME/.local/lib/anfs"
  # the machine's list only: no tool default (ANFS_ORGS_DEFAULT empty), no org declarations
  export ANFS_ORGS_DEFAULT=
  printf 'organizations:\n' > "$HOME/.config/anfs/organizations.yml"
  HOOKS="$DEV/home/.local/bin/anfs-hooks"
}

# A bare repo <name> with one commit on main, cloneable over file://. Prints its URL.
mkbare() {
  local name="$1" seed="$T/seed/$1"
  git init -q -b main "$seed"
  echo "$name" > "$seed/README"
  git -C "$seed" add -A
  git -C "$seed" commit -q -m "init $name"
  git clone -q --bare "$seed" "$T/bare/$name.git"
  printf 'file://%s\n' "$T/bare/$name.git"
}

# An organisation <org> and its default source <org>/anfs, a bare repo cloned at sources/<org>/anfs
# and its URL the source's origin in the machine's organizations.yml. Prints the clone's path.
mksource() {
  local org="$1" url
  url=$(mkbare "$org")
  mkdir -p "$SOURCES/$org"
  git clone -q "$url" "$SOURCES/$org/anfs"
  printf '  %s: {sources: {anfs: {origin: "%s"}}}\n' "$org" "$url" >> "$HOME/.config/anfs/organizations.yml"
  printf '%s\n' "$SOURCES/$org/anfs"
}

# An organisation whose default source is a local path: linked, not cloned
mklocal() {
  local org="$1" dir="$T/local/$1"
  mkdir -p "$dir" "$SOURCES/$org"
  git init -q -b main "$dir"
  ln -s "$dir" "$SOURCES/$org/anfs"
  printf '  %s: {sources: {anfs: {origin: "%s"}}}\n' "$org" "$dir" >> "$HOME/.config/anfs/organizations.yml"
}

# commit <dir> [file]: one more commit in a worktree or clone
commit() {
  local f="${2:-change}"
  echo "$RANDOM" >> "$1/$f"
  git -C "$1" add -A
  git -C "$1" commit -q -m "change $f"
}
