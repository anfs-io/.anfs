#!/usr/bin/env bats
# anfs tool bench (core's lib/anfs/bench.sh; anfs-vez6n): a package's set timed (its tools' -h, its
# bench/run's rows) and each row beside the last release's of this host, as vrm perf gives them:
# over +20% warn, over +100% fail (exit 1), a change under 10 ms ok whatever its percent, a row
# with no last one new. Nothing written: the history is vrm's, only read.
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

@test "bench: no regression: each row beside the last release's, ok; the tool's -h is new; bench/run given the contract" {
  now "fast_list 100 110" "fast_list 1000 380" "fast_quick - 5"
  run bench
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *$'fast list\t100\t110\t100\t+10%\tok'* ]] || { echo "$output"; false; }
  [[ "$output" == *$'fast list\t1000\t380\t400\t-5%\tok'* ]]
  [[ "$output" == *$'fast quick\t-\t5\t5\t+0%\tok'* ]]
  [[ "$output" =~ fast\ -h$'\t'-$'\t'[0-9]+$'\t'-$'\t'-$'\t'new ]] || { echo "$output"; false; }
  [[ "$output" == *"against anfs 0.1.0 on $host"*"nothing written"* ]]
  [ "$(cat "$T/run.args")" = "-r 1 -d $T/fixtures/fast" ]
  [ "$(cat "$T/vrm.calls")" = "perf anfs --last --host $host --json" ]
}

@test "bench: over +20% warns (exit 0); over +100% fails (exit 1); under the floor (10 ms) is ok whatever its percent" {
  now "fast_list 100 130" "fast_list 1000 400" "fast_quick - 12"
  run bench
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *$'fast list\t100\t130\t100\t+30%\twarn'* ]] || { echo "$output"; false; }
  [[ "$output" == *$'fast quick\t-\t12\t5\t+140%\tok'* ]] || { echo "$output"; false; }
  now "fast_list 100 130" "fast_list 1000 900" "fast_quick - 5"
  run bench
  [ "$status" -eq 1 ]
  [[ "$output" == *$'fast list\t1000\t900\t400\t+125%\tfail'* ]] || { echo "$output"; false; }
  [[ "$output" == *$'fast list\t100\t130\t100\t+30%\twarn'* ]]
}

@test "bench: --json the table's keys; --sizes given to bench/run; --release names the history" {
  now "fast_list 100 100"
  ANFS_TABLE= run --separate-stderr bench --sizes 100 --release acme --json
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$(jq -r '.[] | select(.benchmark == "fast list") | [.size, .ms, .last, .change, .status] | join(" ")' <<< "$output")" = "100 100 100 +0% ok" ]
  [ "$(cat "$T/run.args")" = "-r 1 -d $T/fixtures/fast -s 100" ]
  [ "$(cat "$T/vrm.calls")" = "perf acme --last --host $host --json" ]
}

@test "bench: no history (vrm has none): every row new, nothing to fail; nothing written" {
  rm "$T/history.json"
  now "fast_list 100 900"
  run bench
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *$'fast list\t100\t900\t-\t-\tnew'* ]] || { echo "$output"; false; }
  [[ "$output" == *"no history to compare with"* ]]
  # what it wrote: the fixtures' directory only (the history is vrm's, never written)
  [ "$(cd "$HOME" && find . -newer "$P/package.yml" -type f | grep -v '^./.cache/' | sort)" = "" ]
}

@test "bench: a package's bench/run that fails is said, the rows it printed kept; a malformed row dropped" {
  printf '#!/usr/bin/env bash\nprintf "fast list\\t100\\t50\\nnot a row\\n"\necho "it broke" >&2\nexit 3\n' > "$P/bench/run"
  run bench
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *"bench/run exits 3: it broke"* ]] || { echo "$output"; false; }
  [[ "$output" == *$'fast list\t100\t50\t100\t-50%\tok'* ]]
  [[ "$output" != *"not a row"* ]]
}
