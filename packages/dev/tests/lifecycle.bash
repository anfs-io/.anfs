# The lifecycle loops' host-side logic (sourced by `lifecycle`; tested by lifecycle.bats with no
# VM): the results table, snags, step timing, the guest-state diff that says what implode left,
# the sudo request a hands-off run reports, the git config that pins GitHub's repos to old
# commits, and the user source fixture built into a git repo.
#
# Nothing here starts a machine. LC_OUT is the run's directory: results.tsv (loop, step, result,
# seconds, note), snags.txt (one line per snag, ready to file), and a log per step.

# apt-get as the loops run it as root: waiting up to 10 min for the dpkg lock, which a fresh
# guest's unattended-upgrades holds for its first minutes (run 7: apt-get install exit 100)
# shellcheck disable=SC2034  # lifecycle's
LC_APT_GET="apt-get -o DPkg::Lock::Timeout=600"

# lc_init <dir>: the run's directory, emptied of an earlier run's results
lc_init() {
  LC_OUT="$1"
  mkdir -p "$LC_OUT/logs"
  : > "$LC_OUT/results.tsv"
  : > "$LC_OUT/snags.txt"
}

# lc_fmt_time <seconds>: m:ss, or h:mm:ss from an hour
lc_fmt_time() {
  local s="$1"
  if (( s >= 3600 )); then
    printf '%d:%02d:%02d' $((s / 3600)) $((s % 3600 / 60)) $((s % 60))
  else
    printf '%d:%02d' $((s / 60)) $((s % 60))
  fi
}

# lc_slug <text>: a file name for a step
lc_slug() {
  local s
  s=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-')
  s="${s#-}"
  printf '%s' "${s%-}"
}

# lc_snag <loop> <text>: one line to file (chorus new item --kind bug), deduplicated
lc_snag() {
  local line="- [$1] $2"
  grep -qxF -- "$line" "$LC_OUT/snags.txt" 2>/dev/null || printf '%s\n' "$line" >> "$LC_OUT/snags.txt"
}

# lc_record <loop> <step> <result> <seconds> [note]: one row. result is pass, fail, timeout, skip
# or info; a fail or a timeout is a snag too (its note, else the step's name)
lc_record() {
  local loop="$1" step="$2" result="$3" secs="$4" note="${5:-}"
  note="${note//$'\t'/ }"
  note="${note//$'\n'/ }"
  printf '%s\t%s\t%s\t%s\t%s\n' "$loop" "$step" "$result" "$secs" "$note" >> "$LC_OUT/results.tsv"
  case "$result" in
    fail) lc_snag "$loop" "$step: ${note:-failed}" ;;
    timeout) lc_snag "$loop" "$step: timed out after $(lc_fmt_time "$secs") (a prompt, or a hang)${note:+; $note}" ;;
  esac
}

# lc_timeout <seconds> <cmd...>: the command (a function too) in its own process group, which is
# killed whole when the time is up (the ssh under pmm exec with it): status 124, as coreutils'
lc_timeout() {
  local secs="$1" pid watcher rc flag had_m=false
  shift
  flag=$(mktemp "${TMPDIR:-/tmp}/lc-timeout.XXXXXX") || return 1
  [[ $- == *m* ]] && had_m=true
  set -m
  "$@" &
  pid=$!
  ( sleep "$secs"; echo timeout > "$flag"; kill -TERM -- "-$pid" 2>/dev/null; sleep 10
    kill -KILL -- "-$pid" 2>/dev/null ) </dev/null >/dev/null 2>&1 &
  watcher=$!
  $had_m || set +m
  wait "$pid" && rc=0 || rc=$?
  kill -TERM -- "-$watcher" 2>/dev/null || true
  wait "$watcher" 2>/dev/null || true
  [[ -s "$flag" ]] && rc=124
  rm -f "$flag"
  return $rc
}

# lc_last_line <log>: its last line that is not blank, for a note
lc_last_line() {
  grep -v '^[[:space:]]*$' "$1" 2>/dev/null | tail -n 1 | cut -c1-160
}

# lc_mtime <file>: its modification time, in epoch seconds (GNU stat, else BSD's)
lc_mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null; }

# lc_old_core_known <log>: which of old core's (00c99a7's) own failures on a fresh machine the log
# shows, that a person then worked around; nothing (status 1) for any other. Both fixed since.
#   pcm-first  anfs install system wants pcm before its own packages put it there (core 0f664be)
#   ui-reader  pcm validates core/ui, whose allowed mount is core/nats's reader password file,
#              and old core's system stack has no core/nats to make it (anfs-cs1r, pcm 0.16.2)
lc_old_core_known() {
  local l
  l=$(cat "$1" 2>/dev/null) || return 1
  if grep -q "pcm is not installed, and the stack has containers" <<<"$l"; then echo pcm-first
  elif grep -Eq "allowed mount '[^']*/nats/users/reader'.* does not exist" <<<"$l"; then echo ui-reader
  else return 1
  fi
}

# lc_run <loop> <step> <seconds> <cmd...>: runs the command under a timeout, stdin from
# /dev/null, its output to the step's log; records pass, fail (exit N: the log's last line) or
# timeout. Returns the command's status (124: timed out). LC_STEP_LOG is the log's path. An exit
# listed in LC_EXPECT (e.g. 77, "needs a terminal", in a hands-off run) is recorded as info.
# A step whose log was silent for its last LC_QUIET_MIN seconds (60) or more, and that was not
# timed out, says so in its note: the time went to a wait after the last line it printed (a
# guest-side wait or a process holding the session open), not to the work the log shows.
LC_STEP_N=0
lc_run() {
  local loop="$1" step="$2" secs="$3" start rc
  shift 3
  LC_STEP_N=$((LC_STEP_N + 1))
  mkdir -p "$LC_OUT/logs/$loop"
  LC_STEP_LOG="$LC_OUT/logs/$loop/$(printf '%02d' "$LC_STEP_N")-$(lc_slug "$step").log"
  printf '   %-10s %s ...\n' "$loop" "$step" >&2
  start=$SECONDS
  lc_timeout "$secs" "$@" </dev/null >"$LC_STEP_LOG" 2>&1
  rc=$?
  local quiet="" m
  m=$(lc_mtime "$LC_STEP_LOG") && [[ "$m" =~ ^[0-9]+$ ]] && (( rc != 124 )) &&
    (( EPOCHSECONDS - m >= ${LC_QUIET_MIN:-60} )) && quiet="; quiet for its last $((EPOCHSECONDS - m))s"
  if (( rc == 0 )); then
    lc_record "$loop" "$step" pass $((SECONDS - start)) "${quiet#; }"
  elif [[ " ${LC_EXPECT:-} " == *" $rc "* ]]; then
    lc_record "$loop" "$step" info $((SECONDS - start)) "exit $rc: $(lc_last_line "$LC_STEP_LOG")$quiet"
  elif (( rc == 124 )); then
    lc_record "$loop" "$step" timeout $((SECONDS - start)) "log: $LC_STEP_LOG"
  else
    lc_record "$loop" "$step" fail $((SECONDS - start)) "exit $rc: $(lc_last_line "$LC_STEP_LOG")$quiet (log: $LC_STEP_LOG)"
  fi
  lc_warnings "$loop" "$step" "$LC_STEP_LOG"
  return $rc
}

# lc_warnings <loop> <step> <log>: each warning a step printed is a snag to read (bp1's install.sh
# printed two that were wrong). Homebrew's and apt's own chatter is not ours.
lc_warnings() {
  local loop="$1" step="$2" log="$3" line w
  [[ -f "$log" ]] || return 0
  w=$(sed 's/\x1b\[[0-9;]*m//g' "$log" \
    | grep -E '^[[:space:]]*(warning|warn|WARNING|!!)[: ]' \
    | grep -Ev '^[[:space:]]*(Warning: (No available formula|Treating|You are using|.*is already installed)|WARNING: apt does not have a stable CLI)' \
    | sort -u)
  [[ -n "$w" ]] || return 0
  while IFS= read -r line; do
    lc_snag "$loop" "$step warned: $(printf '%s' "$line" | cut -c1-200)"
  done < <(head -n 20 <<<"$w")
}

# lc_table: the results as a table, a TOTAL per loop (the sum of its steps' times; FAIL when any
# row failed or timed out), and the snags. Exit 1 when anything failed.
lc_table() {
  local status=0
  awk -F'\t' '
    function t(s) { return s >= 3600 ? sprintf("%d:%02d:%02d", s/3600, (s%3600)/60, s%60) : sprintf("%d:%02d", s/60, s%60) }
    BEGIN { printf "%-10s %-48s %-8s %8s  %s\n", "LOOP", "STEP", "RESULT", "TIME", "NOTE" }
    {
      if (!($1 in total)) { order[++n] = $1; res[$1] = "pass" }
      total[$1] += $4
      if ($3 == "fail" || $3 == "timeout") res[$1] = "FAIL"
      r = ($3 == "fail" || $3 == "timeout") ? toupper($3) : $3
      note = length($5) > 90 ? substr($5, 1, 87) "..." : $5
      printf "%-10s %-48s %-8s %8s  %s\n", $1, substr($2, 1, 48), r, t($4), note
    }
    END {
      for (i = 1; i <= n; i++) printf "%-10s %-48s %-8s %8s\n", order[i], "TOTAL", res[order[i]], t(total[order[i]])
    }' "$LC_OUT/results.tsv"
  grep -Eq $'\t(fail|timeout)\t' "$LC_OUT/results.tsv" && status=1
  if [[ -s "$LC_OUT/snags.txt" ]]; then
    printf '\nSnags (%s), one line each to file:\n' "$LC_OUT/snags.txt"
    cat "$LC_OUT/snags.txt"
  fi
  return $status
}

# --- What implode left: the guest's state, before and after ---
#
# A state is lines "<kind> <what>", sorted: file and link (under $HOME, from ./), ssh (a digest of
# each file in ~/.ssh but known_hosts), sys (system paths the toolkit may write), shell
# (/etc/shells), login (the login shell), unit and uunit (system and user unit files), urun
# (running user units), linger, apt, brew (brew leaves), cask, proc (the user's processes).
# LC_STATE_SCRIPT prints it in the guest, as the user.
# shellcheck disable=SC2016,SC2034 # the guest's, read by lifecycle
LC_STATE_SCRIPT='
cd ~ || exit 1
find . -mindepth 1 -maxdepth 6 \( -path ./.cache/Homebrew -o -path ./.local/share/mise -o -path ./.npm -o -path ./.rustup -o -path ./.cargo -o -path ./.local/share/containers \) -prune -printf "file %p\n" -o -type l -printf "link %p -> %l\n" -o -printf "file %p\n" 2>/dev/null
[ -d .ssh ] && find .ssh -type f ! -name known_hosts -exec sha256sum {} + 2>/dev/null | awk "{print \"ssh \" \$1 \" ./\" \$2}"
find /etc/apt/sources.list.d /etc/apt/keyrings /usr/share/keyrings /etc/sudoers.d /etc/systemd/system /etc/profile.d /usr/local/bin /usr/local/lib /home/linuxbrew -maxdepth 2 -printf "sys %p\n" 2>/dev/null
sed -n "s/^\//shell \//p" /etc/shells
echo "login $(getent passwd "$(id -un)" | cut -d: -f7)"
systemctl list-unit-files --no-legend --no-pager 2>/dev/null | awk "{print \"unit \" \$1}"
systemctl --user list-unit-files --no-legend --no-pager 2>/dev/null | awk "{print \"uunit \" \$1}"
systemctl --user list-units --state=running --no-legend --no-pager --plain 2>/dev/null | awk "{print \"urun \" \$1}"
echo "linger $(loginctl show-user "$(id -un)" -p Linger --value 2>/dev/null)"
dpkg-query -W -f="apt \${Package}\n" 2>/dev/null
for b in /home/linuxbrew/.linuxbrew/bin/brew "$HOME/.linuxbrew/bin/brew"; do
  [ -x "$b" ] || continue
  "$b" leaves 2>/dev/null | sed "s/^/brew /"
  "$b" list --cask 2>/dev/null | sed "s/^/cask /"
done
ps -u "$(id -un)" -o comm= 2>/dev/null | sort -u | sed "s/^/proc /"
'

# Lines that change by themselves: never a leftover, never a deletion. The test's own processes
# (its shells, curl, the state script's tools) and its ssh session's scope (session-N.scope, gone
# when the session ends) included
LC_VOLATILE_RE='^(file|link) \./(\.bash_history|\.sudo_as_admin_successful|\.lesshst|\.wget-hsts|\.viminfo|\.python_history)( |$)|^proc (bash|sh|dash|sshd|sshd-session|ps|sort|find|sed|awk|grep|cut|uniq|head|tail|tr|cat|xargs|tee|env|sudo|timeout|sleep|sha256sum|dpkg-query|loginctl|systemctl|systemd|\(sd-pam\)|brew|ruby|getent|id|comm|portable-ruby|curl)$|^urun .*(\.slice|\.scope)$|^u?unit session-[^ ]*\.scope$|^urun (dbus|pipewire|wireplumber|gpg-agent|dirmngr|keyboxd)'

# What a plain implode keeps on purpose (core: anfs implode's last list; roundtrip's IGNORE_RE):
# Homebrew and its base formulas, mise and its tools, podman's storage, GitHub's host keys, the
# bootstrap record, the XDG directories install.sh made, space contents, and Homebrew's own trust
# file and its lock (~/.config/homebrew/trust.json{,.lock}, brew writes them)
LC_KEPT_RE='^(file|link) \./(\.cache|\.local|\.local/share|\.local/state|\.config|\.ssh|\.ssh/known_hosts|\.config/ruby|\.config/ruby/default-gems)( |$)|^(file|link) \./(\.cache/(Homebrew|mise|aube|sigstore-rust|containers)|\.homebrew|\.npm|\.rustup|\.cargo|\.local/share/(mise|containers)|\.cache/containers|\.local/state/mise|\.local/state/anfs|\.config/mise|spaces)(/| |$)|^(file|link) \./\.config/homebrew(/trust\.json(\.lock)?)?( |$)|^brew (yq|mise|bash)$|^sys /home/linuxbrew( |/|$)'
# implode --all keeps only the XDG directories (once something else lives there) and spaces
LC_KEPT_ALL_RE='^(file|link) \./(\.config|\.local|\.local/share)( |$)|^(file|link) \./spaces(/| |$)'
# Reported for a person to read, not failed: system software and its units (install.sh's
# prerequisites and the distro's podman stay with the system), their repositories and keys; the
# user units and processes podman's apt dependencies bring (dbus, gnupg's agents, podman's own;
# catatonit is podman's pause process); netavark's units however they show, and the wants
# directories the distro's units are linked into (default.target.wants, firewalld.service.wants:
# netavark's firewalld-reload). Not ~/.config/systemd/user: anfs's own units' (anfs-nats, anfs-rpc)
# and podman.socket's enable makes its *.target.wants, which core's remove must prune: a leftover
LC_REVIEW_RE='^(apt|unit|shell) |^sys /(etc/apt|usr/share/keyrings)/|^sys /etc/systemd/system/(.*/)?netavark-|^sys /etc/systemd/system/(default\.target|firewalld\.service)\.wants$|^(uunit|urun) (dbus|gpg-agent|keyboxd|dirmngr|podman)[-.@]|^proc (catatonit|dbus-daemon)$'
# Gone after implode but not implode's doing, reported for review: Debian's apt-listchanges reacts
# to apt installing podman's dependencies (its timer's wants link)
LC_DELETED_REVIEW_RE='^(sys /etc/systemd/system/(.*/)?apt-listchanges\.|u?unit apt-listchanges\.)'

# lc_diff_state <before> <after> [plain|all]: what changed, one "<class>\t<line>" each. Classes:
# left (added, unexpected: the run fails), kept (added on purpose), review (added system software,
# or gone by the system's doing, "<line> (gone)": read it), deleted (was there before and is gone:
# fails; a process that ended is not)
lc_diff_state() {
  local before="$1" after="$2" mode="${3:-plain}" kept="$LC_KEPT_RE" line
  [[ "$mode" == all ]] && kept="$LC_KEPT_ALL_RE"
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    if [[ "$line" =~ $kept ]]; then printf 'kept\t%s\n' "$line"
    elif [[ "$line" =~ $LC_REVIEW_RE ]]; then printf 'review\t%s\n' "$line"
    else printf 'left\t%s\n' "$line"
    fi
  done < <(comm -13 <(grep -Ev "$LC_VOLATILE_RE" "$before" | LC_ALL=C sort -u) \
                    <(grep -Ev "$LC_VOLATILE_RE" "$after" | LC_ALL=C sort -u))
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    [[ "$line" =~ ^(proc|urun|linger)\  ]] && continue
    if [[ "$line" =~ $LC_DELETED_REVIEW_RE ]]; then printf 'review\t%s (gone)\n' "$line"
    else printf 'deleted\t%s\n' "$line"
    fi
  done < <(comm -23 <(grep -Ev "$LC_VOLATILE_RE" "$before" | LC_ALL=C sort -u) \
                    <(grep -Ev "$LC_VOLATILE_RE" "$after" | LC_ALL=C sort -u))
}

# lc_leftovers <loop> <before> <after> <plain|all> <out>: the diff written to <out>, a row for
# each class, a snag per unexpected line (left, deleted; ~/.ssh's own row). Returns 1 on any.
lc_leftovers() {
  local loop="$1" before="$2" after="$3" mode="$4" out="$5" n status=0 line class rows
  lc_diff_state "$before" "$after" "$mode" > "$out"
  if grep -Eq $'^(left|deleted)\tssh ' "$out"; then
    lc_record "$loop" "implode: ~/.ssh untouched" fail 0 "$(grep -Ec $'^(left|deleted)\tssh ' "$out") file(s) changed (see $out)"
    status=1
  else
    lc_record "$loop" "implode: ~/.ssh untouched" pass 0
  fi
  for class in left deleted; do
    n=$(grep -c "^$class"$'\t' "$out" || true)
    if (( n > 0 )); then
      lc_record "$loop" "implode: nothing $class" fail 0 "$n line(s) (see $out)"
      status=1
      rows=$(grep "^$class"$'\t' "$out")
      while IFS=$'\t' read -r _ line; do
        [[ "$line" == ssh\ * ]] && continue
        lc_snag "$loop" "implode $([[ $class == left ]] && echo left || echo deleted): $line"
      done < <(head -n 40 <<<"$rows")
    else
      lc_record "$loop" "implode: nothing $class" pass 0
    fi
  done
  for class in kept review; do
    n=$(grep -c "^$class"$'\t' "$out" || true)
    lc_record "$loop" "implode: $class (by design)" info 0 "$n line(s) (see $out)"
  done
  return $status
}

# --- Dangling links in ~ ---

# Not anfs's, reported for review: mise's own state, a link per config file it has trusted or
# used, left dangling when that config is removed (core's mise conf.d toml of a package an upgrade
# cleared: run 8). `mise prune`-style cleanup is mise's business, not anfs's
LC_DANGLING_REVIEW_RE='/\.local/state/mise/tracked-configs/'

# lc_dangling <loop> <file>: <file>'s dangling links (a path per line, the guest's find -xtype l)
# as rows: "check: no dangling link in ~" fails on any but the review ones (a snag each), and an
# info row counts those. Returns 1 on a failure.
lc_dangling() {
  local loop="$1" file="$2" line n
  local -a left=() review=()
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    if [[ "$line" =~ $LC_DANGLING_REVIEW_RE ]]; then review+=("$line"); else left+=("$line"); fi
  done < "$file"
  (( ${#review[@]} == 0 )) ||
    lc_record "$loop" "dangling links: mise's tracked-configs (review)" info 0 "${#review[@]} link(s): mise's own state (see $file)"
  if (( ${#left[@]} == 0 )); then
    lc_record "$loop" "check: no dangling link in ~" pass 0
    return 0
  fi
  n=${#left[@]}
  lc_record "$loop" "check: no dangling link in ~" fail 0 "$n link(s): ${left[*]:0:5}"
  for line in "${left[@]:0:20}"; do lc_snag "$loop" "dangling link: $line"; done
  return 1
}

# --- Hands-off: what a run that could not sudo asked for ---

# lc_sudo_request <log>: what ppm's _system_sudo reported when it could not prompt (exit 77),
# as one line: "apt <package...>" (an admin installs them), "prefix" (the Homebrew prefix),
# "other <message>"; nothing when the log asks for nothing
lc_sudo_request() {
  local msg
  msg=$(sed 's/\x1b\[[0-9;]*m//g' "$1" 2>/dev/null | grep -E 'needs sudo|sudo is required|it needs sudo') || true
  msg=$(head -n 1 <<<"$msg")
  [[ -n "$msg" ]] || return 0
  if [[ "$msg" =~ ask\ an\ admin\ to\ install:\ (.*)\ \(it\ needs\ sudo ]] ||
     [[ "$msg" =~ ask\ an\ admin\ to\ install:\ (.*)$ ]]; then
    local what="${BASH_REMATCH[1]}"
    if [[ "$what" == "create the Homebrew prefix" ]]; then echo prefix
    else echo "apt ${what//,/ }"
    fi
  elif [[ "$msg" == *"Homebrew"* ]]; then
    echo prefix
  else
    echo "other $(printf '%s' "$msg" | sed 's/^[^:]*: //' | cut -c1-160)"
  fi
}

# --- Upgrade from old: GitHub's repos pinned to old commits ---

# lc_pin_env <dir> <name>=<github path>...: export lines that send every fetch of
# github.com/<path> (https or ssh, with or without .git) to the bare repo <dir>/<name>.git,
# through git's environment config (GIT_CONFIG_COUNT): no file is written, and once the variables
# are gone the same remotes fetch GitHub again, as a host's would after time passed
lc_pin_env() {
  local dir="$1" i=0 pair name path url
  shift
  for pair in "$@"; do
    name="${pair%%=*}" path="${pair#*=}"
    for url in "https://github.com/$path" "https://github.com/$path.git" \
               "git@github.com:$path" "git@github.com:$path.git"; do
      printf 'export GIT_CONFIG_KEY_%d=%q GIT_CONFIG_VALUE_%d=%q\n' \
        "$i" "url.$dir/$name.git.insteadOf" "$i" "$url"
      i=$((i + 1))
    done
  done
  printf 'export GIT_CONFIG_COUNT=%d\n' "$i"
}

# --- The user source ---

# lc_build_user_source <fixtures/lifecycle> <out.git>: a bare repo whose first commit is old/
# (tag old) and second new/ (tag new, main)
lc_build_user_source() {
  local fx="$1" out="$2" w
  w=$(mktemp -d "${TMPDIR:-/tmp}/lc-user.XXXXXX") || return 1
  (
    set -e
    export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
    g() { git -C "$w" -c user.name=lifecycle -c user.email=lifecycle@localhost "$@"; }
    git init -q -b main "$w"
    cp -R "$fx/old/." "$w/"
    g add -A && g commit -q -m "lcuser: the shape before YAML lists (user.list, anfs.conf, stack/op)"
    g tag old
    find "$w" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +
    cp -R "$fx/new/." "$w/"
    g add -A && g commit -q -m "lcuser: organization.yml, anfs.env, anfs/1password, a skill"
    g tag new
    rm -rf "$out"
    git clone -q --bare "$w" "$out"
  )
  local rc=$?
  rm -rf "$w"
  return $rc
}
