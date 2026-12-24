#!/usr/bin/env bats
# anfs tool bench (core's lib/anfs/bench.sh; anfs-vez6n): a package's set timed (its tools' -h, its
# bench/run's rows), the rows on stdout and only they (BENCHMARK SIZE MS: piped, TSV a caller
# redirects; --header a first line of the keys; --json), and on stderr each row beside the last
# release's of this host, as vrm perf gives them: over +20% warn, over +100% fail (exit 1), a
# change under 10 ms ok whatever its percent, a row with no last one new. Nothing written: the
# history is its release's (vrm's freeze appends it), only read here.
#
# A temp HOME (dev_setup: every XDG directory inside it), a core checkout's library
# (dev_core_dir); one package, fast, in a temp source: a tool (its -h) and a bench/run that prints
# the test's fake timings; a stub vrm that answers `vrm perf` from the test's fake history.
# Run: bats packages/dev/tests/bench.bats </dev/null (core: helper.bash's dev_core_dir)

load helper
bats_require_minimum_version 1.5.0

unset ANFS_WORK ANFS_WORK_SAID
unset ANFS_RUN ANFS_AS ANFS_ACTOR ANFS_SPACE ANFS_EVENT_SPOOL $(for _p in ${ANFS_TEST_UNSET:-}; do compgen -v "$_p"; done)

setup() {
  dev_setup
  export ANFS_LIB="$CORE/distro/lib/anfs" ANFS_CORE_DIR="$CORE"
  TOOL="$DEV/home/.local/bin/anfs-tool"
  P="$T/src/packages/fast"
  mkdir -p "$P/home/.local/bin" "$P/bench" "$T/bin"
  printf 'version: 0.1.0\ndescription: "fast: a tool to time"\n' > "$P/package.yml"
  printf '#!/usr/bin/env bash\necho "fast: a tool to time"\n' > "$P/home/.local/bin/fast"
  # bench/run: the contract's arguments recorded, the fake rows printed
  cat > "$P/bench/run" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" > "$BENCH_T/run.args"
cat "$BENCH_T/now.tsv"
EOF
  chmod +x "$P/home/.local/bin/fast" "$P/bench/run"
  # vrm: its calls recorded; `perf <release> --last --host <h> --json` answers from history.json
  cat > "$T/bin/vrm" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$BENCH_T/vrm.calls"
[[ "$1" == perf && -f "$BENCH_T/history.json" ]] || exit 1
cat "$BENCH_T/history.json"
EOF
  chmod +x "$T/bin/vrm"
  export PATH="$T/bin:$PATH" BENCH_T="$T" BENCH_FIXTURES="$T/fixtures"
  # the last release's rows: fast list at 100 and 1000 entries, a quick one at 5 ms
  host=$(uname -s | sed 's/Darwin/mac/; s/Linux/linux/')-$(uname -m)
  jq -n --arg h "$host" '[
    {release:"0.1.0", date:"2026-12-20", host:$h, benchmark:"fast list", size:"100", ms:"100"},
    {release:"0.1.0", date:"2026-12-20", host:$h, benchmark:"fast list", size:"1000", ms:"400"},
    {release:"0.1.0", date:"2026-12-20", host:$h, benchmark:"fast quick", size:"-", ms:"5"}]' > "$T/history.json"
}

now() { printf '%s\n' "$@" | tr ' ' '\t' | sed 's/_/ /' > "$T/now.tsv"; }
bench() { timeout 120 "$TOOL" bench "$P" -r 1 "$@" </dev/null; }
# every line of stdout a row: <benchmark> TAB <size> TAB <ms>
only_rows() { ! grep -vE $'^[^\t]+\t[^\t]+\t[0-9]+$' <<< "$1"; }

@test "bench: stdout the rows only; on stderr each row beside the last release's, ok; the tool's -h new; bench/run given the contract" {
  now "fast_list 100 110" "fast_list 1000 380" "fast_quick - 5"
  run --separate-stderr bench
  [ "$status" -eq 0 ] || { echo "$output$stderr"; false; }
  only_rows "$output" || { echo "$output"; false; }
  [ "$(grep -v '^fast -h' <<< "$output")" = "$(printf 'fast list\t100\t110\nfast list\t1000\t380\nfast quick\t-\t5')" ] || { echo "$output"; false; }
  [[ "$output" =~ ^fast\ -h$'\t'-$'\t'[0-9]+$'\n' ]] || { echo "$output"; false; }
  [[ "$stderr" == *"4 benchmarks against anfs 0.1.0 on $host (vrm perf anfs): 0 over +100%, 0 over +20%, 1 new; nothing written"* ]] || { echo "$stderr"; false; }
  [[ "$stderr" != *warning* ]]
  [ "$(cat "$T/run.args")" = "-r 1 -d $T/fixtures/fast" ]
  [ "$(cat "$T/vrm.calls")" = "perf anfs --last --host $host --json" ]
}

@test "bench: over +20% warns (exit 0); over +100% fails (exit 1); under the floor (10 ms) is ok whatever its percent; stdout the rows either way" {
  now "fast_list 100 130" "fast_list 1000 400" "fast_quick - 12"
  run --separate-stderr bench
  [ "$status" -eq 0 ] || { echo "$output$stderr"; false; }
  only_rows "$output"
  [[ "$stderr" == *"warning: warn fast list 100: 130 ms, 100 ms at the last (+30%)"* ]] || { echo "$stderr"; false; }
  [[ "$stderr" != *"fast quick"* ]]
  [[ "$stderr" == *"0 over +100%, 1 over +20%, 1 new"* ]]
  now "fast_list 100 130" "fast_list 1000 900" "fast_quick - 5"
  run --separate-stderr bench
  [ "$status" -eq 1 ]
  only_rows "$output" || { echo "$output"; false; }
  [[ "$output" == *$'fast list\t1000\t900'* ]]
  [[ "$stderr" == *"fail fast list 1000: 900 ms, 400 ms at the last (+125%)"* ]] || { echo "$stderr"; false; }
  [[ "$stderr" == *"warn fast list 100: 130 ms, 100 ms at the last (+30%)"* ]]
}

@test "bench: --json the list's keys; --sizes given to bench/run; --release names the history" {
  now "fast_list 100 100"
  ANFS_TABLE= run --separate-stderr bench --sizes 100 --release acme --json
  [ "$status" -eq 0 ] || { echo "$output$stderr"; false; }
  [ "$(jq -r '.[] | select(.benchmark == "fast list") | [.size, .ms] | join(" ")' <<< "$output")" = "100 100" ]
  [ "$(jq -r '.[0] | keys | join(",")' <<< "$output")" = "benchmark,ms,size" ]
  [ "$(cat "$T/run.args")" = "-r 1 -d $T/fixtures/fast -s 100" ]
  [ "$(cat "$T/vrm.calls")" = "perf acme --last --host $host --json" ]
  [[ "$stderr" == *"against acme 0.1.0"* ]]
}

@test "bench: --header piped, a first line of the keys (--columns' too); none in --json" {
  now "fast_list 100 100"
  ANFS_TABLE= run --separate-stderr bench --header
  [ "$status" -eq 0 ] || { echo "$output$stderr"; false; }
  [ "$(head -1 <<< "$output")" = "$(printf 'benchmark\tsize\tms')" ]
  only_rows "$(tail -n +2 <<< "$output")"
  [ "$(grep -c . <<< "$output")" = 3 ]
  ANFS_TABLE= run --separate-stderr bench --header --columns=benchmark,ms
  [ "$(head -1 <<< "$output")" = "$(printf 'benchmark\tms')" ]
  [ "$(tail -1 <<< "$output")" = "$(printf 'fast list\t100')" ]
  ANFS_TABLE= run --separate-stderr bench --header --json
  jq -e 'length == 2' <<< "$output" >/dev/null || { echo "$output"; false; }
}

@test "bench: the caller redirects: >> appends the rows, the lines before untouched" {
  now "fast_list 100 100" "fast_quick - 5"
  printf '%s\n' "# a history's note" "$(printf 'benchmark\tsize\tms')" "$(printf 'fast list\t100\t90')" > "$T/h.tsv"
  before=$(cat "$T/h.tsv")
  bench >> "$T/h.tsv" 2>/dev/null
  bench >> "$T/h.tsv" 2>/dev/null
  [ "$(head -n 3 "$T/h.tsv")" = "$before" ]
  [ "$(grep -c . "$T/h.tsv")" = 9 ]
  only_rows "$(tail -n +3 "$T/h.tsv")" || { cat "$T/h.tsv"; false; }
  [ "$(grep -c $'^fast quick\t-\t5$' "$T/h.tsv")" = 2 ]
}

@test "bench: no history (vrm has none): every row new, nothing to fail; nothing written" {
  rm "$T/history.json"
  now "fast_list 100 900"
  run --separate-stderr bench
  [ "$status" -eq 0 ] || { echo "$output$stderr"; false; }
  only_rows "$output"
  [[ "$output" == *$'fast list\t100\t900'* ]] || { echo "$output"; false; }
  [[ "$stderr" == *"no history to compare with"* ]]
  [[ "$stderr" == *"against no release"*"2 new"* ]] || { echo "$stderr"; false; }
  # what it wrote: the fixtures' directory only (the history is vrm's, never written)
  [ "$(cd "$HOME" && find . -newer "$P/package.yml" -type f | grep -v '^./.cache/' | sort)" = "" ]
}

@test "bench: a package's bench/run that fails is said on stderr, the rows it printed kept; a malformed row dropped" {
  printf '#!/usr/bin/env bash\nprintf "fast list\\t100\\t50\\nnot a row\\n"\necho "it broke" >&2\nexit 3\n' > "$P/bench/run"
  run --separate-stderr bench
  [ "$status" -eq 0 ] || { echo "$output$stderr"; false; }
  [[ "$stderr" == *"bench/run exits 3: it broke"* ]] || { echo "$stderr"; false; }
  only_rows "$output" || { echo "$output"; false; }
  [[ "$output" == *$'fast list\t100\t50'* ]]
  [[ "$output$stderr" != *"not a row"* ]]
}
