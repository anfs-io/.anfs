#!/usr/bin/env bats
# anfs tool (lib/anfs/tool.sh): `new` writes a tool from lib/anfs/tool/template, `check` holds a
# package's tools to the standard's mechanical rules. The test that keeps the template honest is
# here: a tool generated into a temp source, installed by the real ppm, its own bats file run and
# `anfs tool check` run on it, all passing. When cli.sh changes, this fails first.
#
# The real anfs and ppm of a core checkout (dev_core_dir) in a temp HOME (every XDG directory inside
# it), their libraries linked from it, and this package's anfs-tool; one local source, mine (the person's own). PATH is
# links to bash 5, yq, bats and timeout, a brew that does nothing, then the system's.
# Run: bats packages/dev/tests/tool.bats </dev/null (core: helper.bash's dev_core_dir)

load helper

unset ANFS_WORK ANFS_WORK_SAID  # a person's ANFS_WORK never reaches a test (lib/anfs/work.sh)
unset ANFS_RUN ANFS_AS ANFS_ACTOR ANFS_SPACE ANFS_EVENT_SPOOL $(for _p in ${ANFS_TEST_UNSET:-}; do compgen -v "$_p"; done)  # nor a run's (anfsd) or a harness's (ANFS_TEST_UNSET)

setup() {
  local pkgs t core
  core=$(dev_core_dir) || skip "no core checkout (set ANFS_CORE_DIR)"
  pkgs="$core/packages"
  PKGS="$pkgs"
  LIB="$pkgs/../distro/lib/anfs"
  # core's directory is that checkout (no source core in the temp HOME): its shipped columns.yml
  export ANFS_CORE_DIR="$core"
  ANFS="$pkgs/../distro/bin/anfs"
  PPM="$pkgs/../distro/bin/ppm"
  T=$(cd -P "$BATS_TEST_TMPDIR" && pwd -P)
  export HOME="$T/home"
  mkdir -p "$HOME/.local/lib" "$HOME/.config/anfs" "$HOME/.local/share/anfs/sources" \
    "$HOME/.local/state/ppm/installed" "$T/bin" "$T/tmp"
  export ANFS_LIB="$(cd "$LIB" && pwd)"
  ln -s "$pkgs/../distro/lib/ppm" "$HOME/.local/lib/ppm"
  # anfs tool is anfs/dev's anfs-tool: in the home's bin, as ppm links it, so anfs runs it
  mkdir -p "$HOME/.local/bin"
  ln -s "$BATS_TEST_DIRNAME/../home/.local/bin/anfs-tool" "$HOME/.local/bin/anfs-tool"
  for t in bash yq timeout; do
    command -v "$t" >/dev/null || continue
    ln -s "$(command -v "$t")" "$T/bin/$t"
  done
  # bats finds its own files from where it is: run, not linked (this one's bin/bats: on a test's
  # PATH, bats is its libexec's)
  if [[ -x "${BATS_ROOT:-}/bin/bats" ]]; then
    printf '#!/bin/sh\nexec "%s" "$@"\n' "$BATS_ROOT/bin/bats" > "$T/bin/bats"
    chmod +x "$T/bin/bats"
  fi
  printf '#!/bin/sh\nexit 0\n' > "$T/bin/brew"
  chmod +x "$T/bin/brew"
  # mine, a local path, is the person's own organisation's default source (gitsrc_own_repo: the
  # machine's first that a bare name reaches)
  SRC="$T/srcs/mine"
  mkdir -p "$SRC/packages"
  mkdir -p "$HOME/.local/share/anfs/sources/mine"
  ln -s "$SRC" "$HOME/.local/share/anfs/sources/mine/anfs"
  printf 'organizations:\n  mine:\n    resolve: auto\n    priority: 1\n    sources:\n      anfs: {origin: "%s"}\n' "$SRC" > "$HOME/.config/anfs/machine.yml"
}

# A command of this clone in a clean environment: the temp HOME, every XDG directory in it
run_env() {
  env -i ANFS_MACHINE_DEFAULT= ANFS_LIB="${ANFS_LIB:-}" HOME="$HOME" PATH="$HOME/.local/bin:$T/bin:/usr/bin:/bin:/usr/sbin:/sbin" USER=tester \
    TMPDIR="$T/tmp" LANG=en_US.UTF-8 COLUMNS=80 TERM=dumb \
    XDG_CONFIG_HOME="$HOME/.config" XDG_DATA_HOME="$HOME/.local/share" \
    XDG_STATE_HOME="$HOME/.local/state" XDG_CACHE_HOME="$HOME/.cache" XDG_RUNTIME_DIR="$T/run" \
    ANFS_LOG=off ANFS_EVENT_LOG=off ANFS_CORE_DIR="$ANFS_CORE_DIR" ${ENV_EXTRA:-} "$@" </dev/null
}
anfs() { run_env "$ANFS" "$@"; }
ppm() { run_env "$PPM" "$@"; }

# The rows of `anfs tool check` whose STATUS is <status>, CHECK only
rows() { awk -F'\t' -v s="$1" '$2 == s { print $1 }' <<< "$output"; }

@test "new: the package, every file filled in, in the source named by its directory" {
  run anfs tool new demo --source "$SRC" --description "demo: notes kept as files"
  [ "$status" -eq 0 ]
  [[ "${lines[0]}" == *"demo"*"created"*"$SRC/packages/demo"* ]]
  [ "${lines[1]}" = "next: ppm install mine/demo" ]
  local d="$SRC/packages/demo"
  run find "$d" -type f
  [ "${#lines[@]}" -eq 6 ]
  [ -x "$d/home/.local/bin/demo" ]
  [ -f "$d/home/.config/demo/demo.env" ]
  [ -f "$d/home/.config/sh/20-tools/demo.sh" ]
  [ -f "$d/tests/demo.bats" ]
  [ -f "$d/README.md" ]
  run grep -rlF '{{' "$d"
  [ "$status" -eq 1 ]
  [ "$(yq -r '.description' "$d/package.yml")" = "demo: notes kept as files" ]
  grep -qx 'description: "demo: notes kept as files"' "$d/package.yml"
  grep -qx '#DEMO_STALE_DAYS=30' "$d/home/.config/demo/demo.env"
  grep -qx 'anfs_complete demo' "$d/home/.config/sh/20-tools/demo.sh"
  grep -q '^CLI_TOOL=demo$' "$d/home/.local/bin/demo"
  # no temp directory left beside it
  [ "$(ls -A "$SRC/packages")" = demo ]
}

@test "new: the person's own source by default; a name with a dash; --json" {
  run anfs tool new my-tool --json
  [ "$status" -eq 0 ]
  # an action's JSON Lines (units/cli/09): the item, then the result
  [ "$(yq -p json -r 'select(has("item")) | .status' <<< "$output")" = created ]
  [ "$(yq -p json -r 'select(has("result")) | .result.package' <<< "$output")" = mine/my-tool ]
  [ "$(yq -p json -r 'select(has("result")) | .result.path' <<< "$output")" = "$SRC/packages/my-tool" ]
  grep -qx '#MY_TOOL_STALE_DAYS=30' "$SRC/packages/my-tool/home/.config/my-tool/my-tool.env"
  [ "$(yq -r '.description' "$SRC/packages/my-tool/package.yml")" = "my-tool, an anfs tool" ]
}

@test "new: refuses a package that is there, a bad name, a long or quoted description, an unknown source" {
  mkdir -p "$SRC/packages/demo"
  run anfs tool new demo
  [ "$status" -eq 73 ]
  [[ "$output" == *"packages/demo is there already"* ]]
  run anfs tool new Demo
  [ "$status" -eq 64 ]
  run anfs tool new anfs-demo
  [ "$status" -eq 64 ]
  run anfs tool new other --description "$(printf 'x%.0s' {1..80})"
  [ "$status" -eq 64 ]
  run anfs tool new other --description 'say "hi"'
  [ "$status" -eq 64 ]
  run anfs tool new other --source nowhere
  [ "$status" -eq 1 ]
  [ "${lines[1]}" = "next: anfs source list" ]
  [ ! -e "$SRC/packages/other" ]
}

# The template, kept honest: generated, installed by ppm, its own tests and the check pass
@test "a new tool installs, passes its own tests, and passes anfs tool check" {
  [[ -x "$T/bin/bats" ]] || skip "no bats"
  run anfs tool new demo --description "demo: notes kept as files"
  [ "$status" -eq 0 ]
  run ppm install mine/demo
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -L "$HOME/.local/bin/demo" ]
  [ -L "$HOME/.config/demo/demo.env" ]
  [ -L "$HOME/.config/sh/20-tools/demo.sh" ]
  # the installed command runs
  mkdir -p "$HOME/.local/share/demo/items"
  echo "The first" > "$HOME/.local/share/demo/items/alpha"
  run run_env demo list
  [ "$status" -eq 0 ]
  [ "$output" = $'alpha\tok\tThe first' ]
  # its own bats file
  ENV_EXTRA="ANFS_TEST_LIB=$LIB" run run_env bats "$SRC/packages/demo/tests/demo.bats"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [[ "$output" == *"1..8"* ]]
  # the check: no fail, no warn but the time
  run anfs tool check mine/demo
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -z "$(rows fail)" ]
  run anfs tool check demo --json
  [ "$status" -eq 0 ]
  [ "$(yq -p json -r '[.[] | select(.status == "fail")] | length' <<< "$output")" = 0 ]
  [ "$(yq -p json -r '[.[] | select(.check == "demo help-levels")][0].rule' <<< "$output")" = H1 ]
  [ "$(yq -p json -r '.[0].package' <<< "$output")" = mine/demo ]
  local c
  for c in package.yml description tests libraries settings completion errors help-levels \
    command-help help-width unknown-command json color detail; do
    [ "$(yq -p json -r "[.[] | select(.check == \"demo $c\")][0].status" <<< "$output")" = ok ] ||
      { echo "demo $c is not ok"; return 1; }
  done
  # show's item comes from the list, which has no rows in the check's empty HOME
  for c in detail-json detail-text; do
    [ "$(yq -p json -r "[.[] | select(.check == \"demo $c\")][0].detail" <<< "$output")" = \
      "show: no list rows in an empty HOME" ] || { echo "demo $c is not skip"; return 1; }
  done
}

@test "check: detail: a show with no --detail, or one answering with anfs_result, fails" {
  run anfs tool new demo
  local b="$SRC/packages/demo/home/.local/bin/demo"
  run anfs tool check "$SRC/packages/demo"
  [[ "$output" == *$'demo detail\tok\tdeclared: show'* ]]
  sed -i.bak -e '/^  --detail "item:Name status description path"$/d' \
    -e 's/^  --example "demo show <item>" \\$/  --example "demo show <item>"/' \
    -e 's/^  anfs_detail$/  anfs_result item "$item"/' "$b"
  rm -f "$b.bak"
  run anfs tool check "$SRC/packages/demo"
  [ "$status" -eq 1 ]
  [[ "$output" == *$'demo detail\tfail\tno --detail: show; anfs_result in a cmd_*show*: .local/bin/demo:'* ]]
}

@test "check: kinds: a declared kind needs its manifest, a list and a show; none owned is a skip" {
  run anfs tool new demo
  run anfs tool check "$SRC/packages/demo"
  [[ "$output" == *$'demo kinds\tskip\towns no kind'* ]]
  printf 'meta:\n  kinds:\n    - {name: demos, noun: demo}\n' >> "$SRC/packages/demo/package.yml"
  run anfs tool check "$SRC/packages/demo"
  [[ "$output" == *$'demo kinds\tok\tdemos (list, show)'* ]]
  # a second kind: its own <noun> list and show, which demo has not
  printf '    - {name: gadgets, noun: gadget, manifest: gadget.md}\n    - {name: logs, class: record, noun: log}\n' \
    >> "$SRC/packages/demo/package.yml"
  run anfs tool check "$SRC/packages/demo"
  [ "$status" -eq 1 ]
  [[ "$output" == *$'demo kinds\tfail\tgadgets: no list (gadget list), logs: no list (log list)'* ]]
  # another tool's kind is not demo's
  yq -i '.meta.kinds = [{"name": "demos", "noun": "demo"}, {"name": "others", "tool": "other", "manifest": "-"}]' \
    "$SRC/packages/demo/package.yml"
  run anfs tool check "$SRC/packages/demo"
  [[ "$output" == *$'demo kinds\tok\tdemos (list, show)'* ]]
  yq -i '.meta.kinds = [{"name": "demos", "noun": "demo", "manifest": "demo.md"}]' "$SRC/packages/demo/package.yml"
  run anfs tool check "$SRC/packages/demo"
  [[ "$output" == *$'demo kinds\twarn\tdemos: demo.md is not YAML'* ]]
}

@test "new --records: install and remove with --by on record.sh; its tests and the check pass" {
  [[ -x "$T/bin/bats" ]] || skip "no bats"
  run anfs tool new rec --records
  [ "$status" -eq 0 ]
  local d="$SRC/packages/rec"
  grep -q 'record.sh' "$d/home/.local/bin/rec"
  grep -q '^cmd_install()' "$d/home/.local/bin/rec"
  run grep -rlF '{{' "$d"
  [ "$status" -eq 1 ]
  # without it: none of that
  run anfs tool new plain
  not grep -q 'record.sh\|cmd_install\|--by' "$SRC/packages/plain/home/.local/bin/plain"
  not grep -q '@test "install' "$SRC/packages/plain/tests/plain.bats"
  ENV_EXTRA="ANFS_TEST_LIB=$LIB" run run_env bats "$d/tests/rec.bats"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [[ "$output" == *"1..13"* ]]
  run anfs tool check "$d"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [[ "$output" == *$'rec claims\tok\t--by on install remove'* ]]
  [[ "$output" == *$'rec stack-blind\tok'* ]]
}

@test "check: columns: a list's headers are words of columns.yml; a first column that names no row, a word it lacks, SOURCE beside a kind fail" {
  run anfs tool new cols
  local b="$SRC/packages/cols/home/.local/bin/cols"
  run anfs tool check "$SRC/packages/cols"
  [[ "$output" == *$'cols columns\tok\tevery list\'s headers are words of columns.yml'* ]]
  sed -i.bak 's/--table "ITEM:item STATUS:status DESCRIPTION:description :path"/--table "NAME:item STATUS:status BLURB:description :path"/' "$b"
  run anfs tool check "$SRC/packages/cols"
  [ "$status" -eq 1 ]
  [[ "$output" == *$'cols columns\tfail\t'*'NAME STATUS BLURB: NAME names no kind or row; BLURB is no word of columns.yml'* ]]
  sed -i.bak 's/--table "NAME:item STATUS:status BLURB:description :path"/--table "PACKAGE:item STATUS:status SOURCE:description :path"/' "$b"
  rm -f "$b.bak"
  run anfs tool check "$SRC/packages/cols"
  [[ "$output" == *$'cols columns\tfail\t'*'PACKAGE STATUS SOURCE: a SOURCE column (the first is <org>/<name>)'* ]]
}

@test "check: claims: a tool on record.sh without --by fails; matching a caller's prefix fails" {
  run anfs tool new rec --records
  local b="$SRC/packages/rec/home/.local/bin/rec"
  # --by gone from remove, and a stack: claim read for meaning
  sed -i.bak -e 's/^  --opt "--by CLAIM: Whose claim to drop.*$/  \\/' \
    -e 's/^cmd_remove() {$/cmd_remove() {\n  case "${CLI_OPT[by]:-}" in stack:*) : ;; esac/' "$b"
  rm -f "$b.bak"
  run anfs tool check "$SRC/packages/rec"
  [ "$status" -eq 1 ]
  [[ "$output" == *$'rec claims\tfail\trecords who asked (by:, record.sh); no --by on: remove'* ]]
  [[ "$output" == *$'rec stack-blind\tfail\tmatches a caller\'s claim: .local/bin/rec:'* ]]
}

@test "new --commit: the package committed in its source, and only it; without: where to commit it" {
  export GIT_CONFIG_GLOBAL="$T/gitconfig" GIT_CONFIG_NOSYSTEM=1
  git config --global user.name Test && git config --global user.email t@example.com
  git -C "$SRC" init -q -b main && echo x > "$SRC/README" && git -C "$SRC" add README &&
    git -C "$SRC" commit -q -m seed
  echo y > "$SRC/other"
  ENV_EXTRA="GIT_CONFIG_GLOBAL=$T/gitconfig GIT_CONFIG_NOSYSTEM=1" run anfs tool new demo --commit
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [[ "$output" == *"committed $(git -C "$SRC" rev-parse --short HEAD) in $SRC"* ]]
  [ "$(git -C "$SRC" log -1 --format=%s)" = "anfs tool new demo" ]
  [ "$(git -C "$SRC" show --name-only --format= HEAD | sed 's|/.*||' | sort -u)" = packages ]
  [ "$(git -C "$SRC" status --porcelain)" = "?? other" ]
  ENV_EXTRA="GIT_CONFIG_GLOBAL=$T/gitconfig GIT_CONFIG_NOSYSTEM=1" run anfs tool new two
  [ "$status" -eq 0 ]
  [[ "$output" == *"next: commit it in $SRC (--commit does it)"* ]]
  [ "$(git -C "$SRC" rev-list --count HEAD)" -eq 2 ]
  ENV_EXTRA="GIT_CONFIG_GLOBAL=$T/gitconfig GIT_CONFIG_NOSYSTEM=1 ANFS_COMMIT=auto" run anfs tool new three
  [ "$(git -C "$SRC" log -1 --format=%s)" = "anfs tool new three" ]
}

@test "check: commit: anfs_wrote without --writes-source fails; declared is ok; a commit-it hint warns; none skips" {
  run anfs tool new wr
  local b="$SRC/packages/wr/home/.local/bin/wr"
  run anfs tool check "$SRC/packages/wr"
  [[ "$output" == *$'wr commit\tskip\twrites into no source'* ]]
  # the hint, and nothing recorded: a source written undeclared
  sed -i.bak 's/^cli_dispatch "\$@"$/_said() { anfs_next "commit it in the source"; }\ncli_dispatch "$@"/' "$b"
  run anfs tool check "$SRC/packages/wr"
  [[ "$output" == *$'wr commit\twarn\tsays to commit what it wrote (.local/bin/wr:'* ]]
  # recorded, not declared
  sed -i.bak 's/^_said() {.*$/_said() { anfs_wrote "$HOME\/x"; }/' "$b"
  run anfs tool check "$SRC/packages/wr"
  [ "$status" -eq 1 ]
  [[ "$output" == *$'wr commit\tfail\trecords what it writes (anfs_wrote), and no command declares --writes-source'* ]]
  # declared
  sed -i.bak 's/^\(cli_cmd show .*\) --grant read \\$/\1 --grant read --writes-source \\/' "$b"
  grep -q 'writes-source' "$b"
  rm -f "$b.bak"
  run anfs tool check "$SRC/packages/wr"
  [[ "$output" == *$'wr commit\tok\t--commit on show'* ]]
}

@test "check: claims: a tool on record.sh only for its lock records nobody's claim: skip, not fail" {
  run anfs tool new locker
  local b="$SRC/packages/locker/home/.local/bin/locker"
  # cim's shape: record.sh sourced, the run lock taken, no by: and no --by
  sed -i.bak 's/^cli_dispatch "\$@"$/source "$ANFS_LIB_DIR\/record.sh"\n_lock() { anfs_record_lock "$HOME\/run.lock" \&\& anfs_record_unlock "$HOME\/run.lock"; }\ncli_dispatch "$@"/' "$b"
  rm -f "$b.bak"
  grep -q 'record.sh' "$b"
  run anfs tool check "$SRC/packages/locker"
  echo "$output"
  [[ "$output" == *$'locker claims\tskip\trecords nobody\'s claim (no by:, no --by)'* ]]
}

@test "check: each rule fails what breaks it; exit 1" {
  run anfs tool new demo
  local d="$SRC/packages/demo" b="$SRC/packages/demo/home/.local/bin/demo"
  # an unquoted description (a SHOULD: warn); a setting not documented; an Error: line; an unknown
  # command that prints more than 3 lines; no completion; a ppm install without --by
  sed -i.bak 's/^description: "\(.*\)"$/description: \1/' "$d/package.yml"
  sed -i.bak '/^#DEMO_STALE_DAYS=/d' "$d/home/.config/demo/demo.env"
  sed -i.bak 's/^anfs_complete demo$//' "$d/home/.config/sh/20-tools/demo.sh"
  sed -i.bak 's/^cli_dispatch "\$@"$/case "${1:-}" in zz*) echo "Error: no"; seq 5; exit 64 ;; esac\ncli_dispatch "$@"/' "$b"
  printf '_fetch() {\n  ppm install -y anfs/jq || anfs_die "ppm install anfs/jq failed"\n}\n' >> "$b"
  rm -f "$d"/*.bak "$d"/home/.config/*/*.bak "$d"/home/.config/sh/20-tools/*.bak "$b.bak"
  run anfs tool check "$d"
  [ "$status" -eq 1 ]
  run rows fail
  [ "$output" = "$(printf '%s\n' "demo settings" "demo completion" "demo errors" "demo calls" \
    "demo unknown-command")" ]
  run anfs tool check "$d"
  run rows warn
  [[ "$output" == *"demo description"* ]]
  [[ "$(anfs tool check "$d")" == *$'demo calls\tfail\tinstalls or removes through another tool without --by: .local/bin/demo:'* ]]
}

@test "check: description one string under 80 (MUST); an Internal setting is accounted for" {
  run anfs tool new demo
  local d="$SRC/packages/demo"
  printf 'version: 0.1.0\ndescription: [a, b]\n' > "$d/package.yml"
  # read with a default, listed under the Internal heading: not a setting, no row against it
  printf 'h="${DEMO_HOOK:-}"\n' >> "$d/home/.local/bin/demo"
  printf '# DEMO_HOOK: a test hook\n' >> "$d/home/.config/demo/demo.env"
  run anfs tool check "$d"
  [ "$status" -eq 1 ]
  [[ "$output" == *$'demo description\tfail\tnot one line of text (!!seq)'* ]]
  [[ "$output" == *$'demo settings\tok\t1 in demo.env'* ]]
  # a stale Internal line is caught like a stale setting
  sed -i.bak '/DEMO_HOOK:-/d' "$d/home/.local/bin/demo"
  run anfs tool check "$d"
  [[ "$output" == *$'demo settings\tfail\tnot read: DEMO_HOOK'* ]]
}

@test "check: anfs.min: above the anfs it is developed against warns; at or below is ok; none, no row" {
  local have
  have=$(sed -n 's/^version: *//p' "$ANFS_CORE_DIR/releases/anfs/release.yml")
  mkdir -p "$SRC/packages/needs/tests"
  touch "$SRC/packages/needs/tests/needs.bats"
  printf 'version: 0.1.0\ndescription: "needs: a package"\nmeta: {anfs: {min: 999.0.0}}\n' > "$SRC/packages/needs/package.yml"
  run anfs tool check mine/needs
  [[ "$output" == *$'needs anfs.min\twarn\tmin 999.0.0 is above anfs '"$have"* ]]
  printf 'version: 0.1.0\ndescription: "needs: a package"\nmeta: {anfs: {min: %s}}\n' "$have" > "$SRC/packages/needs/package.yml"
  run anfs tool check mine/needs
  [[ "$output" == *$'needs anfs.min\tok\tmin '"$have, at or below anfs $have"* ]]
  printf 'version: 0.1.0\ndescription: "needs: a package"\n' > "$SRC/packages/needs/package.yml"
  run anfs tool check mine/needs
  [[ "$output" != *"anfs.min"* ]]
}

@test "check: a package not there; a bin that is not a cli.sh tool is not run" {
  run anfs tool check nope
  [ "$status" -eq 1 ]
  [ "${lines[0]}" = "anfs tool: package 'nope' not found" ]
  mkdir -p "$SRC/packages/raw/home/.local/bin" "$SRC/packages/raw/tests"
  printf 'version: 0.1.0\ndescription: "raw: a plain script"\n' > "$SRC/packages/raw/package.yml"
  touch "$SRC/packages/raw/tests/raw.bats"
  printf '#!/bin/sh\ntouch "%s/ran"\n' "$T" > "$SRC/packages/raw/home/.local/bin/raw"
  chmod +x "$SRC/packages/raw/home/.local/bin/raw"
  run anfs tool check mine/raw
  [ "$status" -eq 1 ]
  [[ "$output" == *$'raw libraries\tfail\tno bash.sh paths.sh log.sh cli.sh cli_cmd cli_dispatch'* ]]
  [[ "$output" != *"help-levels"* ]]
  [ ! -e "$T/ran" ]
  # named in meta.scripts: a script, not a tool; not checked as one
  printf 'version: 0.1.0\ndescription: "raw: a plain script"\nmeta:\n  scripts: [raw]\n' \
    > "$SRC/packages/raw/package.yml"
  run anfs tool check mine/raw
  [ "$status" -eq 0 ]
  [[ "$output" == *$'raw tool\tskip\ta script, not a tool (package.yml meta.scripts)'* ]]
  [[ "$output" != *"libraries"* ]]
  [ ! -e "$T/ran" ]
}

@test "anfs tool: in the help, and the template's tool help fits the levels" {
  run anfs tool
  [ "$status" -eq 0 ]
  [[ "$output" == *"new"*"check"* ]]
  run anfs tool check -h
  [ "$status" -eq 0 ]
  (( ${#lines[@]} <= 25 ))
}

@test "check: json: a command that previews (-n), run -n --json, prints JSON only (units/cli/09)" {
  run anfs tool new demo
  local b="$SRC/packages/demo/home/.local/bin/demo"
  run anfs tool check "$SRC/packages/demo"
  [[ "$output" == *$'demo json\tok\tvalid: list, config list'* ]]
  # a prune that previews: text under --json fails; through the helpers it passes
  sed -i.bak 's/^anfs_config_declare$/cli_cmd prune "Delete stale items" --opt "-n --dry-run: Say what would go"\ncmd_prune() { echo "would delete alpha"; }\nanfs_config_declare/' "$b"
  rm -f "$b.bak"
  run anfs tool check "$SRC/packages/demo"
  [ "$status" -eq 1 ]
  [[ "$output" == *$'demo json\tfail\tnot JSON: prune -n'* ]]
  sed -i.bak 's/^cmd_prune() { echo "would delete alpha"; }$/cmd_prune() { anfs_item alpha "would delete"; }/' "$b"
  rm -f "$b.bak"
  run anfs tool check "$SRC/packages/demo"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [[ "$output" == *$'demo json\tok\tvalid: list, config list; JSON only: prune -n'* ]]
}

@test "check: onboard: a question that names a tool, or an id in its prompt, fails" {
  run anfs tool new demo
  local d="$SRC/packages/demo"
  cat >> "$d/package.yml" <<'YML'
onboard:
  steps:
    - name: pick
      questions:
        - name: thing
          prompt: Which thing should we keep?
          help: It is where your notes go.
YML
  run anfs tool check "$d"
  [[ "$output" == *$'demo onboard\tok\t1 question, each with a prompt and a help; no tool names or ids; choices named'* ]]
  sed -i.bak 's/It is where your notes go./ppm installs it for you./' "$d/package.yml"
  run anfs tool check "$d"
  [ "$status" -eq 1 ]
  [[ "$output" == *$'demo onboard\tfail\ta question a newcomer cannot read (a tool\'s name or an id): thing: names ppm'* ]]
  sed -i.bak -e 's/ppm installs it for you./Why./' -e 's/Which thing should we keep?/Keep stack\/notes?/' "$d/package.yml"
  run anfs tool check "$d"
  [[ "$output" == *"thing: an id in its prompt"* ]]
  # the tool's own name counts too
  sed -i.bak 's/Keep stack\/notes?/Should demo keep them?/' "$d/package.yml"
  run anfs tool check "$d"
  [[ "$output" == *"thing: names demo"* ]]
}

@test "check: onboard: a product's name is not a tool's; a command as written or in backticks is" {
  run anfs tool new vault
  local d="$SRC/packages/vault"
  cat >> "$d/package.yml" <<'YML'
onboard:
  steps:
    - name: pick
      questions:
        - name: email
          prompt: What email do you sign in to Vault with?
          help: Your Vault password is never asked for here.
YML
  # "Vault", as written, is the product: the command vault is lowercase
  run anfs tool check "$d"
  [[ "$output" == *$'vault onboard\tok\t1 question'* ]] || { echo "$output"; return 1; }
  # the command in backticks, any case, names the tool
  sed -i.bak 's/Your Vault password is never asked for here./Run `Vault login` later./' "$d/package.yml"
  run anfs tool check "$d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"email: names vault"* ]]
  # a core tool's name, lowercase in prose, still counts
  sed -i.bak 's/Run `Vault login` later./wsm keeps it./' "$d/package.yml"
  run anfs tool check "$d"
  [[ "$output" == *"email: names wsm"* ]]
  # in backticks too
  sed -i.bak 's/wsm keeps it./It is kept by `ppm`./' "$d/package.yml"
  run anfs tool check "$d"
  [[ "$output" == *"email: names ppm"* ]]
  # an id is still refused
  sed -i.bak -e 's/It is kept by `ppm`./Why./' -e 's/What email do you sign in to Vault with?/Sign in to user\/vault?/' "$d/package.yml"
  run anfs tool check "$d"
  [[ "$output" == *"email: an id in its prompt"* ]]
}

@test "check: onboard: a word that is a package's title is a product's name, even lowercase" {
  run anfs tool new vault
  local d="$SRC/packages/vault"
  printf 'title: vault\n' >> "$d/package.yml"
  cat >> "$d/package.yml" <<'YML'
onboard:
  steps:
    - name: pick
      questions:
        - name: email
          prompt: What email do you sign in to vault with?
          help: It stays on this computer.
YML
  run anfs tool check "$d"
  [[ "$output" == *$'vault onboard\tok\t1 question'* ]] || { echo "$output"; return 1; }
  # in backticks it is the command
  sed -i.bak 's/sign in to vault with/sign in to `vault` with/' "$d/package.yml"
  run anfs tool check "$d"
  [ "$status" -eq 1 ]
  [[ "$output" == *"email: names vault"* ]]
}
