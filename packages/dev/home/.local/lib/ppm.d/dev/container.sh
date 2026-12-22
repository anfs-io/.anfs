#!/usr/bin/env bash
# anfs/dev — adds `ppm container`: disposable Linux boxes for testing anfs installs
# Linked to ~/.local/lib/ppm.d/dev/ and sourced by ppm: the `ppm container` commands are declared below
#
# The boxes are pcm services, the containers/anfs-test-<distro> resources (anfs's, by bare name): pcm runs
# them (privileged, declared, so podman works inside), mounts every anfs source read-only at
# /src/<subdir> (the anfs-sources mount set: /src/anfs/kernel, /src/<org>/anfs), and keeps snapshots of them. This command only adds
# what is about testing anfs: running install.sh from the working tree with its own option,
# `--sources /src` (core and the lists' sources linked from the mounts, never pulled). Everything else is pcm's own command, named here for
# convenience. They complement VMs rather than replace them: no systemd services, login sessions
# (chsh) or kernel features (NFS, KVM).
#
# The end-to-end round trip (packages/dev/tests/roundtrip) builds the same boxes without pcm, so
# testing pcm never depends on pcm.

PPM_CONTAINER_INSTALLER_URL=https://raw.githubusercontent.com/anfs-io/system/refs/heads/main/install.sh

cli_group container "Disposable Linux boxes for testing anfs installs (pcm services).
Users: owner (sudo, password 'owner'), other (no sudo). Sources are
mounted read-only, so commands that write into a source fail."
cli_cmd "container list" "The boxes and their snapshots" --alias ls
cli_cmd "container build" "Build the box's image (up builds it when missing); options go to podman build" \
  --passthrough --arg "distro"
cli_cmd "container up" "Start it: pcm up anfs-test-<distro>" --alias start --arg "distro"
cli_cmd "container down" "Stop it" --alias stop --arg "distro"
cli_cmd "container shell" "Login shell as a test user (owner or other)" --arg "distro" --arg "[user]"
cli_cmd "container install" "Run install.sh from the working tree: [owner|other] [--pushed] [installer args]
(--pushed: from GitHub)" --passthrough --arg "distro" --arg "[word...]"
cli_cmd "container snapshot" "Save the box (no name lists its snapshots)" \
  --opt "-y --yes: Do not ask before replacing a snapshot of that name" --arg "distro" --arg "[snapshot]"
cli_cmd "container reset" "Recreate it from a snapshot, or from scratch" \
  --opt "-y --yes: Do not ask before replacing its data" --arg "distro" --arg "[snapshot]"
cli_cmd "container remove" "Remove it and its snapshots" --alias rm \
  --opt "-y --yes: Do not ask before deleting" --arg "distro"

_container_pcm() {
  command -v pcm >/dev/null 2>&1 || { echo "ppm container needs pcm (ppm install anfs/anfs)" >&2; exit 1; }
}
cmd_container_list()     { _container_pcm; _container_list; }
cmd_container_build()    { _container_pcm; _container_distro "$1" && podman build -t "localhost/anfs-test-$1" "${@:2}" "$(pcm path "anfs-test-$1")"; }
cmd_container_up()       { _container_pcm; _container_distro "$1" && pcm up "anfs-test-$1"; }
cmd_container_down()     { _container_pcm; _container_distro "$1" && pcm down "anfs-test-$1"; }
cmd_container_shell()    { _container_pcm; _container_distro "$1" && _container_user "${2:-owner}" && pcm shell "anfs-test-$1" -u "${2:-owner}"; }
cmd_container_install()  { _container_pcm; _container_install "$@"; }
# pcm asks what it asks; a -y given here is passed on
_container_yes() { ! ${CLI_OPT[yes]:-false} || echo -y; }
# with a name, saves one (pcm snapshot create); without, lists them, * the active one
cmd_container_snapshot() {
  _container_pcm; _container_distro "$1" || return
  if [[ -n "${2:-}" ]]; then pcm snapshot create $(_container_yes) "anfs-test-$1" "$2"
  else _container_snapshots "anfs-test-$1"
  fi
}
_container_snapshots() {
  pcm snapshot list "$1" | awk -F'\t' '{ print ($2 == "active" ? "* " : "  ") $1 }'
}
cmd_container_reset()    { _container_pcm; _container_distro "$1" && pcm reset $(_container_yes) "anfs-test-$1" ${2:+"$2"}; }
cmd_container_remove()   { _container_pcm; _container_distro "$1" && pcm remove $(_container_yes) "anfs-test-$1"; }

# What cli.sh asks for on a tab press: the boxes, from the resources' names
complete_distro() {
  local d
  for d in "$ANFS_SOURCES_HOME"/*/*/containers/anfs-test-*/; do
    [[ -d "$d" ]] || continue
    d="${d%/}"
    printf '%s\n' "${d##*/anfs-test-}"
  done | sort -u
}

_container_distros() {
  pcm list --json 2>/dev/null | yq -p json -r '.[].container | sub("^[^/]*/"; "")' 2>/dev/null | sed -n 's/^anfs-test-//p' | sort -u | paste -sd ' ' -
}

_container_distro() {
  if [[ -z "${1:-}" ]] || ! pcm path "anfs-test-$1" >/dev/null 2>&1; then
    echo "Unknown distro '${1:-}'. Available: $(_container_distros)"
    return 1
  fi
}

_container_user() {
  case "${1:-}" in
    owner|other) return 0 ;;
    *) echo "Unknown user '${1:-}'. Test users: owner, other"; return 1 ;;
  esac
}

_container_install() {
  local distro="${1:-}"
  shift 2>/dev/null || true

  local user=owner pushed=false args=()
  if [[ "${1:-}" == "owner" || "${1:-}" == "other" ]]; then
    user="$1"
    shift
  fi
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --pushed) pushed=true ;;
      *) args+=("$1") ;;
    esac
    shift
  done
  _container_distro "$distro" || return 1
  local box="anfs-test-$distro"

  if $pushed; then
    pcm exec "$box" -u "$user" -- bash -c '
      if [[ -L ~/.local/share/anfs/sources/anfs/kernel ]]; then
        echo "the anfs sources are linked to the working tree; ppm container reset '"$distro"' first"
        exit 1
      fi
      if command -v curl >/dev/null 2>&1; then curl -fsSL "$0"; else wget -qO- "$0"; fi | bash -s -- "$@"
    ' "$PPM_CONTAINER_INSTALLER_URL" ${args[@]+"${args[@]}"}
    return
  fi

  # install.sh's own option links core and the lists' sources from the mounts (never pulled); the
  # other mounted organisations are a link at sources/<org>/anfs and `anfs organization add <org>` away. A clone from --pushed would stay.
  pcm exec "$box" -u "$user" -- bash -c '
    if [[ -e ~/.local/share/anfs/sources/anfs/kernel && ! -L ~/.local/share/anfs/sources/anfs/kernel ]]; then
      echo "~/.local/share/anfs/sources/anfs/kernel is a clone (from --pushed); ppm container reset first"
      exit 1
    fi
  ' || return 1

  pcm exec "$box" -u "$user" -- bash /src/anfs/kernel/install.sh --sources /src ${args[@]+"${args[@]}"}
}

_container_list() {
  local d
  for d in $(_container_distros); do
    printf 'anfs-test-%s  %s\n' "$d" "$(pcm ps "anfs-test-$d" --columns=status 2>/dev/null | head -n1)"
    _container_snapshots "anfs-test-$d" 2>/dev/null | sed 's/^/  snapshot /'
  done
}
