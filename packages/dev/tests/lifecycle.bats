#!/usr/bin/env bats
# The lifecycle loops' host-side logic (lifecycle.bash), with no VM: the table, steps and their
# timeouts, snags, the state diff that says what implode left, the sudo request, the GitHub pin,
# the user source fixture. The loops themselves run on a host with pmm (LIFECYCLE.md).

# not <command>: succeeds when it fails (a bare ! fails a test only as its last line)
not() { ! "$@"; }

setup() {
  T=$(cd "$BATS_TEST_TMPDIR" && pwd -P)
  export HOME="$T/home" TMPDIR="$T/tmp" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
  mkdir -p "$HOME" "$TMPDIR"
  unset LC_EXPECT GIT_CONFIG_COUNT
  # shellcheck source=lifecycle.bash
  source "$BATS_TEST_DIRNAME/lifecycle.bash"
  lc_init "$T/out"
}

@test "lc_fmt_time: m:ss under an hour, h:mm:ss from one" {
  [ "$(lc_fmt_time 0)" = 0:00 ]
  [ "$(lc_fmt_time 65)" = 1:05 ]
  [ "$(lc_fmt_time 3725)" = 1:02:05 ]
}

@test "lc_slug: a step's name as a file name" {
  [ "$(lc_slug "install.sh --repo lcuser (again)")" = install-sh-repo-lcuser-again ]
}

@test "lc_table: a row per step, a TOTAL per loop, FAIL when one failed, the snags, exit 1" {
  lc_record onboard "install.sh" pass 600
  lc_record onboard "check: lc-hello runs" fail 2 "exit 1: command not found"
  lc_record upgrade "ppm check" skip 0 "no such command yet"
  run lc_table
  [ "$status" -eq 1 ]
  [[ "$output" == *"LOOP"*"STEP"*"RESULT"*"TIME"* ]]
  [[ "$output" =~ onboard\ +install\.sh\ +pass\ +10:00 ]]
  [[ "$output" =~ onboard\ +check:\ lc-hello\ runs\ +FAIL ]]
  [[ "$output" =~ onboard\ +TOTAL\ +FAIL\ +10:02 ]]
  [[ "$output" =~ upgrade\ +TOTAL\ +pass ]]
  [[ "$output" == *"- [onboard] check: lc-hello runs: exit 1: command not found"* ]]
}

@test "lc_table: exit 0 when nothing failed (skip and info are not failures)" {
  lc_record remote "install.sh (round 1)" info 30 "exit 77"
  lc_record remote "ppm check" skip 0
  lc_record remote "ssh in" pass 1
  run lc_table
  [ "$status" -eq 0 ]
  [[ "$output" =~ remote\ +TOTAL\ +pass ]]
}

@test "lc_snag: a line once" {
  lc_snag a "x"; lc_snag a "x"; lc_snag b "x"
  [ "$(wc -l < "$LC_OUT/snags.txt")" -eq 2 ]
}

@test "lc_run: a pass is recorded, the output is the step's log, stdin is /dev/null" {
  f() { echo "out"; cat; echo "err" >&2; }
  lc_run l "a step" 10 f 2>/dev/null
  [ "$(cut -f1-3 "$LC_OUT/results.tsv")" = $'l\ta step\tpass' ]
  grep -qx out "$LC_STEP_LOG"
  grep -qx err "$LC_STEP_LOG"
}

@test "lc_run: a failure is its exit and the log's last line, and a snag" {
  run lc_run l "a step" 10 bash -c 'echo first; echo "the reason"; exit 3'
  [ "$status" -eq 3 ]
  [ "$(cut -f3 "$LC_OUT/results.tsv")" = fail ]
  grep -q "exit 3: the reason" "$LC_OUT/results.tsv"
  grep -q '^- \[l\] a step: exit 3: the reason' "$LC_OUT/snags.txt"
}

@test "lc_run: a hang is killed whole at its timeout (124), a function included" {
  hang() { sleep 60 | cat; }
  start=$SECONDS
  run lc_run l "a hang" 1 hang
  [ "$status" -eq 124 ]
  (( SECONDS - start < 20 ))
  [ "$(cut -f3 "$LC_OUT/results.tsv")" = timeout ]
  grep -q "timed out" "$LC_OUT/snags.txt"
}

@test "lc_run: an exit in LC_EXPECT is info, not a failure" {
  LC_EXPECT=77 run lc_run l "needs sudo" 10 bash -c 'echo "asks for sudo"; exit 77'
  [ "$status" -eq 77 ]
  [ "$(cut -f3 "$LC_OUT/results.tsv")" = info ]
  [ ! -s "$LC_OUT/snags.txt" ]
}

@test "lc_run: a step that ended after a long silence says so, an exit in LC_EXPECT too (not a timeout)" {
  LC_QUIET_MIN=1 LC_EXPECT=69 run lc_run l "old install" 30 bash -c 'echo "pcm is not installed"; sleep 2; exit 69'
  [ "$status" -eq 69 ]
  [ "$(cut -f3 "$LC_OUT/results.tsv")" = info ]
  grep -Eq $'\t[0-9]+\texit 69: pcm is not installed; quiet for its last [0-9]+s' "$LC_OUT/results.tsv" ||
    { cat "$LC_OUT/results.tsv"; return 1; }
  # a step that printed to its end says nothing of the kind
  LC_QUIET_MIN=60 lc_run l "busy" 10 bash -c 'echo done' 2>/dev/null
  not grep -q "busy.*quiet" "$LC_OUT/results.tsv"
}

@test "lc_old_core_known: old core's own failures a person worked around, by their log" {
  printf '%s\n' "anfs install system" "anfs: pcm is not installed, and the stack has containers (ppm install core/pcm)" > "$T/a.log"
  [ "$(lc_old_core_known "$T/a.log")" = pcm-first ]
  printf '%s\n' "pcm: core/ui: compose.yml: allowed mount '\${HOME}/.local/state/nats/users/reader' (/home/pmm/.local/state/nats/users/reader) does not exist" > "$T/b.log"
  [ "$(lc_old_core_known "$T/b.log")" = ui-reader ]
  echo "something else broke" > "$T/c.log"
  run lc_old_core_known "$T/c.log"
  [ "$status" -eq 1 ]
  [ -z "$output" ]
}

@test "lc_warnings: a tool's warning is a snag; Homebrew's own is not" {
  printf '%s\n' 'warning: rws-anfs lists no source for the repo itself' \
    'Warning: You are using macOS' '==> Pouring yq' 'WARNING: apt does not have a stable CLI interface.' > "$T/log"
  lc_warnings l "install.sh" "$T/log"
  [ "$(wc -l < "$LC_OUT/snags.txt")" -eq 1 ]
  grep -q 'install.sh warned: warning: rws-anfs lists no source' "$LC_OUT/snags.txt"
}

# A state before an install and after its implode
states() {
  cat > "$T/before" <<'EOF'
file ./.ssh
file ./.ssh/authorized_keys
ssh aaaa ./.ssh/authorized_keys
file ./.bash_history
login /bin/bash
apt curl
proc sshd
proc bash
EOF
  cat > "$T/after" <<'EOF'
file ./.ssh
file ./.ssh/authorized_keys
file ./.ssh/known_hosts
ssh aaaa ./.ssh/authorized_keys
file ./.local
file ./.local/share/anfs
link ./.local/bin/anfs -> ../share/anfs/sources/core/packages/anfs/home/.local/bin/anfs
file ./.cache/Homebrew
file ./.local/share/mise/installs
file ./spaces/lcuser
sys /home/linuxbrew/.linuxbrew
brew yq
brew podman
apt curl
apt build-essential
unit podman.service
uunit anfs-rpc.socket
login /bin/bash
proc bash
proc nats-server
EOF
}

@test "lc_diff_state: what implode left, kept on purpose, left for review, and what it deleted" {
  states
  run lc_diff_state "$T/before" "$T/after" plain
  [ "$status" -eq 0 ]
  [[ "$output" == *$'left\tfile ./.local/share/anfs'* ]]
  [[ "$output" == *$'left\tlink ./.local/bin/anfs -> '* ]]
  [[ "$output" == *$'left\tbrew podman'* ]]
  [[ "$output" == *$'left\tuunit anfs-rpc.socket'* ]]
  [[ "$output" == *$'left\tproc nats-server'* ]]
  [[ "$output" == *$'kept\tfile ./.local'* ]]
  [[ "$output" == *$'kept\tfile ./.ssh/known_hosts'* ]]
  [[ "$output" == *$'kept\tfile ./.cache/Homebrew'* ]]
  [[ "$output" == *$'kept\tfile ./.local/share/mise/installs'* ]]
  [[ "$output" == *$'kept\tfile ./spaces/lcuser'* ]]
  [[ "$output" == *$'kept\tsys /home/linuxbrew/.linuxbrew'* ]]
  [[ "$output" == *$'kept\tbrew yq'* ]]
  [[ "$output" == *$'review\tapt build-essential'* ]]
  [[ "$output" == *$'review\tunit podman.service'* ]]
  # the history and the ssh session's own processes are no one's; a process that ended is no loss
  [[ "$output" != *bash_history* ]]
  [[ "$output" != *"proc sshd"* ]]
  [[ "$output" != *deleted* ]]
}

@test "lc_diff_state: the system's and the test's own are review or ignored, never a failure" {
  states
  cat >> "$T/before" <<'EOF'
sys /etc/systemd/system/timers.target.wants/apt-listchanges.timer
unit session-3.scope
uunit session-3.scope
sys /etc/systemd/system/multi-user.target.wants/ssh.service
EOF
  cat >> "$T/after" <<'EOF'
file ./.config/homebrew
file ./.config/homebrew/trust.json
file ./.config/homebrew/trust.json.lock
file ./.config/systemd
file ./.config/systemd/user
file ./.config/systemd/user/default.target.wants
sys /etc/systemd/system/default.target.wants
sys /etc/systemd/system/firewalld.service.wants
sys /etc/systemd/system/firewalld.service.wants/netavark-firewalld-reload.service
proc catatonit
proc dbus-daemon
proc curl
unit netavark-dhcp-proxy.service
unit netavark-dhcp-proxy.socket
unit netavark-firewalld-reload.service
uunit dbus.service
uunit dbus.socket
uunit gpg-agent.socket
uunit gpg-agent-ssh.socket
uunit keyboxd.socket
uunit dirmngr.socket
uunit podman-auto-update.service
uunit podman.socket
uunit podman-restart.service
unit session-9.scope
EOF
  run lc_diff_state "$T/before" "$T/after" plain
  [ "$status" -eq 0 ]
  [[ "$output" == *$'kept\tfile ./.config/homebrew/trust.json.lock'* ]]
  [[ "$output" == *$'kept\tfile ./.config/homebrew/trust.json'$'\n'* ]]
  [[ "$output" == *$'review\tsys /etc/systemd/system/timers.target.wants/apt-listchanges.timer (gone)'* ]]
  for l in "proc catatonit" "proc dbus-daemon" "unit netavark-dhcp-proxy.service" "unit netavark-dhcp-proxy.socket" \
           "unit netavark-firewalld-reload.service" "uunit dbus.service" "uunit dbus.socket" "uunit gpg-agent.socket" \
           "uunit gpg-agent-ssh.socket" "uunit keyboxd.socket" "uunit dirmngr.socket" "uunit podman-auto-update.service" \
           "uunit podman.socket" "uunit podman-restart.service" "sys /etc/systemd/system/default.target.wants" \
           "sys /etc/systemd/system/firewalld.service.wants" \
           "sys /etc/systemd/system/firewalld.service.wants/netavark-firewalld-reload.service"; do
    [[ "$output" == *$'review\t'"$l"* ]] || { echo "not review: $l"; return 1; }
  done
  [[ "$output" != *curl* && "$output" != *session-* ]]
  # a unit file that goes for no system reason is still a deletion
  [[ "$output" == *$'deleted\tsys /etc/systemd/system/multi-user.target.wants/ssh.service'* ]]
  # and anfs's own user units stay leftovers, with the wants directories their enable made (core's
  # remove is to prune them)
  [[ "$output" == *$'left\tuunit anfs-rpc.socket'* ]]
  [[ "$output" == *$'left\tfile ./.config/systemd/user/default.target.wants'* ]]
}

@test "lc_diff_state --all: Homebrew, mise and the host keys are leftovers too" {
  states
  run lc_diff_state "$T/before" "$T/after" all
  [[ "$output" == *$'left\tbrew yq'* ]]
  [[ "$output" == *$'left\tfile ./.cache/Homebrew'* ]]
  [[ "$output" == *$'left\tsys /home/linuxbrew/.linuxbrew'* ]]
  [[ "$output" == *$'left\tfile ./.ssh/known_hosts'* ]]
  [[ "$output" == *$'kept\tfile ./.local'* ]]
  [[ "$output" == *$'kept\tfile ./spaces/lcuser'* ]]
}

@test "lc_leftovers: ~/.ssh changed fails its own row; every leftover is a snag" {
  states
  sed -i.bak 's/^ssh aaaa/ssh bbbb/' "$T/after"
  run lc_leftovers reinstall "$T/before" "$T/after" plain "$T/left.tsv"
  [ "$status" -eq 1 ]
  grep -q $'reinstall\timplode: ~/.ssh untouched\tfail' "$LC_OUT/results.tsv"
  grep -q $'reinstall\timplode: nothing left\tfail' "$LC_OUT/results.tsv"
  grep -q $'reinstall\timplode: nothing deleted\tfail' "$LC_OUT/results.tsv"
  grep -q $'reinstall\timplode: kept (by design)\tinfo' "$LC_OUT/results.tsv"
  grep -q '^- \[reinstall\] implode left: file ./.local/share/anfs$' "$LC_OUT/snags.txt"
  grep -q '^- \[reinstall\] implode left: brew podman$' "$LC_OUT/snags.txt"
  not grep -q 'implode .*: ssh ' "$LC_OUT/snags.txt"
}

@test "lc_leftovers: a clean implode passes" {
  states
  cp "$T/before" "$T/after"
  echo "file ./.cache/Homebrew" >> "$T/after"
  run lc_leftovers reinstall "$T/before" "$T/after" plain "$T/left.tsv"
  [ "$status" -eq 0 ]
  not grep -q $'\tfail\t' "$LC_OUT/results.tsv"
}

@test "lc_dangling: a dangling link fails; mise's own tracked-configs are review, not a failure (run 8)" {
  printf '%s\n' /home/pmm/.local/state/mise/tracked-configs/1a2b3c /home/pmm/.config/zsh/op.zsh > "$T/d"
  run lc_dangling upgrade "$T/d"
  [ "$status" -eq 1 ]
  grep -q $'upgrade\tcheck: no dangling link in ~\tfail\t0\t1 link(s): /home/pmm/.config/zsh/op.zsh' "$LC_OUT/results.tsv"
  grep -q $'upgrade\tdangling links: mise\'s tracked-configs (review)\tinfo\t0\t1 link(s)' "$LC_OUT/results.tsv"
  grep -q '^- \[upgrade\] dangling link: /home/pmm/.config/zsh/op.zsh$' "$LC_OUT/snags.txt"
  not grep -q 'tracked-configs' "$LC_OUT/snags.txt"
  # mise's alone (a config it tracked was removed: mise's own state) passes
  lc_init "$T/out2"
  echo /home/pmm/.local/state/mise/tracked-configs/1a2b3c > "$T/d"
  run lc_dangling onboard "$T/d"
  [ "$status" -eq 0 ]
  grep -q $'onboard\tcheck: no dangling link in ~\tpass' "$LC_OUT/results.tsv"
  grep -q $'onboard\tdangling links: mise\'s tracked-configs (review)\tinfo' "$LC_OUT/results.tsv"
  : > "$T/d"
  lc_init "$T/out3"
  run lc_dangling onboard "$T/d"
  [ "$status" -eq 0 ]
  not grep -q info "$LC_OUT/results.tsv"
}

@test "lc_sudo_request: what a run that could not sudo asked an admin for" {
  echo "ppm: Installing system packages needs sudo; ask an admin to install: build-essential procps file (it needs sudo: run it in a terminal, or set SUDO_ASKPASS)" > "$T/a"
  [ "$(lc_sudo_request "$T/a")" = "apt build-essential procps file" ]
  echo "ppm: Installing system packages needs sudo; ask an admin to install: create the Homebrew prefix (it needs sudo: run it in a terminal, or set SUDO_ASKPASS)" > "$T/b"
  [ "$(lc_sudo_request "$T/b")" = prefix ]
  echo "ppm: Installing Homebrew needs sudo; ask an admin to create the Homebrew prefix for agent: sudo mkdir -p /home/linuxbrew/.linuxbrew && sudo chown -R agent /home/linuxbrew (then run this again) (it needs sudo: run it in a terminal, or set SUDO_ASKPASS)" > "$T/b2"
  [ "$(lc_sudo_request "$T/b2")" = prefix ]
  echo "anfs: sudo is required to install Homebrew" > "$T/c"
  [ "$(lc_sudo_request "$T/c")" = prefix ]
  echo "ppm: registering the shell needs sudo to write /etc/shells" > "$T/d"
  [[ "$(lc_sudo_request "$T/d")" == other\ * ]]
  echo "all good" > "$T/e"
  [ -z "$(lc_sudo_request "$T/e")" ]
}

@test "lc_pin_env: GitHub's core and stack fetch from local bare repos, in every URL form" {
  for r in core stack; do
    git init -q -b main "$T/seed-$r"
    git -C "$T/seed-$r" -c user.name=t -c user.email=t@t commit -q --allow-empty -m "$r"
    git clone -q --bare "$T/seed-$r" "$T/pin/$r.git"
  done
  eval "$(lc_pin_env "$T/pin" core=anfs-io/system stack=anfs-io/stack)"
  [ "$GIT_CONFIG_COUNT" -eq 8 ]
  want=$(git -C "$T/pin/core.git" rev-parse main)
  for url in https://github.com/anfs-io/system https://github.com/anfs-io/system.git \
             git@github.com:anfs-io/system git@github.com:anfs-io/system.git; do
    [ "$(timeout 20 git ls-remote "$url" refs/heads/main </dev/null | cut -f1)" = "$want" ]
  done
  [ "$(timeout 20 git ls-remote https://github.com/anfs-io/stack refs/heads/main </dev/null | cut -f1)" = "$(git -C "$T/pin/stack.git" rev-parse main)" ]
  # a clone keeps GitHub's URL as its remote: unpinned, it fetches GitHub again
  timeout 20 git clone -q https://github.com/anfs-io/system "$T/clone" </dev/null
  [ "$(git -C "$T/clone" config remote.origin.url)" = https://github.com/anfs-io/system ]
}

@test "lc_build_user_source: old/ then new/, tagged, main on new, modes kept" {
  lc_build_user_source "$BATS_TEST_DIRNAME/fixtures/lifecycle" "$T/lcuser.git"
  b="$T/lcuser.git"
  [ "$(git -C "$b" rev-parse main)" = "$(git -C "$b" rev-parse new)" ]
  [ "$(git -C "$b" rev-parse new~1)" = "$(git -C "$b" rev-parse old)" ]
  git -C "$b" cat-file -e old:packages/anfs/home/.config/anfs/user.list
  git -C "$b" cat-file -e old:packages/anfs/home/.config/anfs/anfs.conf
  not git -C "$b" cat-file -e new:packages/anfs/home/.config/anfs/user.list 2>/dev/null
  git -C "$b" cat-file -e new:organization.yml
  not git -C "$b" cat-file -e new:packages/anfs/home/.config/anfs/user.yml 2>/dev/null
  git -C "$b" show old:stacks/lc-base/stack.yml | grep -q stack/op
  git -C "$b" show new:stacks/lc-base/stack.yml | grep -q anfs/1password
  git -C "$b" ls-tree new packages/hello/home/.local/bin/lc-hello | grep -q '^100755'
  # it names itself lcuser, and its default source is where the loops serve it in the guest, as a
  # git URL: a bare repo's path would be linked as a local source with no files (the onboard loop's
  # first run)
  [ "$(git -C "$b" show new:organization.yml | yq -r '.name')" = lcuser ]
  [ "$(git -C "$b" show new:organization.yml | yq -r '.sources.anfs.origin')" = file:///var/tmp/anfs-lifecycle/lcuser.git ]
  git -C "$b" show old:packages/anfs/home/.config/anfs/user.list | grep -qxF 'file:///var/tmp/anfs-lifecycle/lcuser.git user'
  # old core registers --repo under the alias user (install_repo, PPM_USER_REPO_ALIAS): the old
  # list and stack name it so, or a rerun of install.sh finds no user/anfs
  git -C "$b" show old:stacks/lc-base/stack.yml | grep -qF 'user/anfs, user/hello]'
  # and the loops pass --repo that same URL (install.sh finds the repo's alias by it)
  grep -qF "USRC_DIR=\$LC/lcuser.git; USRC=file://\$USRC_DIR" "$BATS_TEST_DIRNAME/lifecycle"
}

@test "the fixture's YAML parses" {
  command -v yq >/dev/null || skip "no yq"
  for f in "$BATS_TEST_DIRNAME"/fixtures/lifecycle/*/stacks/*/stack.yml \
           "$BATS_TEST_DIRNAME"/fixtures/lifecycle/*/packages/*/package.yml \
           "$BATS_TEST_DIRNAME"/fixtures/lifecycle/new/organization.yml; do
    yq -e '.' "$f" >/dev/null
  done
}

@test "the guest scripts parse" {
  bash -n <<< "$LC_STATE_SCRIPT"
  bash -n "$BATS_TEST_DIRNAME/lifecycle"
}

@test "pipefail: no early-exit reader (grep -q, grep -m, head) is fed by a pipe" {
  # why: the writer dies of SIGPIPE once the reader quits at its match, and pipefail fails the
  # step that matched (anfs-9zu7: anfs list | grep -Eq, exit 141)
  run bash -c 'set -o pipefail; seq 1 200000 | grep -q "^1$"'
  [ "$status" -eq 141 ]
  run bash -c 'set -o pipefail; l=$(seq 1 200000); grep -q "^1$" <<<"$l"'
  [ "$status" -eq 0 ]
  # the loops' own and the guest's scripts, comments aside
  local re='^[^#]*\|[[:space:]]*(head([[:space:]]|$)|grep[[:space:]]([^|]*[[:space:]])?(-[A-Za-z]*[qm][A-Za-z]*|--(quiet|silent|max-count)))'
  # the pattern finds the forms it is for
  printf '%s\n' 'anfs list | grep -Eq "^x"' 't --version | grep -qw v' 'find ~ | head -n 20' 'a | grep -m1 x' > "$T/bad"
  [ "$(grep -cE "$re" "$T/bad")" -eq 4 ]
  run grep -nE "$re" "$BATS_TEST_DIRNAME/lifecycle" "$BATS_TEST_DIRNAME/lifecycle.bash" "$BATS_TEST_DIRNAME/roundtrip-sources"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
}

@test "apt and dpkg as root wait for the dpkg lock (unattended-upgrades holds it on a fresh guest)" {
  # why: run 7's remote person step, apt-get install exit 100: the guest's unattended-upgrades
  # held the lock. Every apt-get call the script makes is LC_APT_GET's, which waits 600 s for it
  [[ "$LC_APT_GET" == "apt-get -o DPkg::Lock::Timeout=600" ]]
  # no other apt, apt-get or dpkg call (dpkg-query only reads, with no lock), comments aside
  local re='^[^#]*(^|[^-[:alnum:]_])(apt|apt-get|dpkg)([[:space:]]+-[^q]|[[:space:]]+(install|update|upgrade|remove|purge|--configure))'
  run bash -c "grep -nE '$re' \"\$@\" | grep -v 'DPkg::Lock::Timeout=600'" _ \
    "$BATS_TEST_DIRNAME/lifecycle" "$BATS_TEST_DIRNAME/lifecycle.bash" "$BATS_TEST_DIRNAME/roundtrip-sources"
  [ "$status" -eq 1 ] || { echo "$output"; return 1; }
}

@test "lifecycle: --help, an unknown argument is 64, no pmm is 1" {
  run "$BATS_TEST_DIRNAME/lifecycle" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"onboard"*"reinstall"*"upgrade"*"remote"* ]]
  run "$BATS_TEST_DIRNAME/lifecycle" sideways
  [ "$status" -eq 64 ]
  PATH="$(dirname "$(command -v bash)"):/usr/bin:/bin" run "$BATS_TEST_DIRNAME/lifecycle" onboard
  [ "$status" -eq 1 ]
  [[ "$output" == *"needs pmm"* ]]
}
