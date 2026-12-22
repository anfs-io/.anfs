#!/usr/bin/env bats
# anfs's space.yml (~/spaces/anfs) as anfsd reads it (agents/02b, 04): the two dispatch rules, their land:
# and verify:, the approvals:, the prompt, post_merge: (core's suite after a merge), and (06b)
# coordinator: claude beside runs that still
# load no settings file, through `anfsd rules` and `anfsd match` (anfsd's one
# parser), never a run. The anfsd is built from
# the runtime beside this checkout (a job's layout: ~/work/<job>/{anfs,runtime}), or $ANFSD;
# skipped when neither is there. claude, anfs-work and anfs are stubs on a PATH of their own:
# nothing is ever started, they only have to be found.
# Run: bats packages/dev/tests/space.bats </dev/null

unset ANFS_WORK ANFS_WORK_SAID  # a person's ANFS_WORK never reaches a test (lib/anfs/work.sh)

setup_file() {
  local rt
  rt="$(cd "$BATS_TEST_DIRNAME/../../../.." && pwd)/runtime/go"
  if [[ -z "${ANFSD:-}" && -f "$rt/go.mod" ]] && command -v go >/dev/null; then
    export ANFSD="$BATS_FILE_TMPDIR/anfsd"
    (cd "$rt" && go build -o "$ANFSD" ./cmd/anfsd) || ANFSD=""
  fi
}

setup() {
  [[ -n "${ANFSD:-}" && -x "$ANFSD" ]] || skip "no anfsd (a runtime checkout beside this one, or ANFSD=<binary>)"
  T="$BATS_TEST_TMPDIR"
  SPACE="$(cd "$BATS_TEST_DIRNAME/../../.." && pwd)/spaces/space.yml"
  mkdir -p "$T/home" "$T/bin"
  for b in claude anfs-work anfs; do printf '#!/bin/sh\nexit 1\n' > "$T/bin/$b"; chmod +x "$T/bin/$b"; done
}

anfsd() { run env -i HOME="$T/home" USER=tester PATH="$T/bin:/usr/bin:/bin" "$ANFSD" "$@"; }

@test "the two rules are ok (enabled), each with land: [merge, install] and its verify:; approvals: all person" {
  anfsd rules --json "$SPACE"
  [ "$status" -eq 0 ]
  [ "$(yq -p json -r '[.[] | .rule + "=" + .status] | join(" ")' <<< "$output")" = "fix-core-report=ok fix-stack-report=ok" ]
  [ "$(yq -p json -r '[.[] | .space_id + " " + .as + " " + .harness + " " + .job] | unique | .[]' <<< "$output")" = "tkj76y3nfx maintainer claude fix-{{subject}}" ]
  [ "$(yq -p json -r '[.[] | (.land | join(","))] | unique | .[]' <<< "$output")" = "merge,install" ]
  [ "$(yq -p json -r '.[0].verify | join(" ")' <<< "$output")" = "anfs work run {{job}} kernel -- packages/anfs/tests/all --changed main --rerun --no-timing" ]
  [[ "$(yq -p json -r '.[1].verify | join(" ")' <<< "$output")" == "anfs work run {{job}} extensions -- sh -c "*' sh {{data.package}}' ]]
  [ "$(yq -p json -r '[.[] | .approvals + " " + .approvals_error] | unique | .[]' <<< "$output")" = "merge=person,install=person,push=person " ]
}

@test "disabled (enabled: false added), both say so and stay valid" {
  mkdir -p "$T/sp/prompts"
  sed 's/^  - {name: \([a-z-]*\),/  - {name: \1, enabled: false,/' "$SPACE" > "$T/sp/space.yml"
  cp "$(dirname "$SPACE")/prompts/report-created.md" "$T/sp/prompts/"
  anfsd rules --json "$T/sp/space.yml"
  [ "$status" -eq 0 ]
  [ "$(yq -p json -r '[.[] | .rule + "=" + .status] | join(" ")' <<< "$output")" = "fix-core-report=disabled fix-stack-report=disabled" ]
}

@test "match: a report from anfs/kernel would start a kernel job; from anfs/extensions an extensions job; none without a source" {
  anfsd match --json --type report.created --space tkj76y3nfx --subject r-20261023-7 --data to=file --data source=anfs/kernel --data package=anfs/pcm \
    --data title="pcm logs" "$SPACE"
  [ "$status" -eq 0 ]
  [ "$(yq -p json -r '.[0].result + " " + .[0].job + " " + (.[0].repos | join(",")) + " " + .[1].result' <<< "$output")" = \
    "submit fix-r-20261023-7 kernel no match" ]
  [ "$(yq -p json -r '(.[0].land | join(",")) + " / " + (.[0].verify | join(" "))' <<< "$output")" = \
    "merge,install / anfs work run fix-r-20261023-7 kernel -- packages/anfs/tests/all --changed main --rerun --no-timing" ]
  [[ "$(yq -p json -r '.[0].prompt' <<< "$output")" == 'A bug report, r-20261023-7, was created in anfs: "pcm logs" (anfs/pcm).'* ]]
  anfsd match --json --type report.created --space tkj76y3nfx --subject r-1 --data to=file --data source=anfs/extensions --data package=anfs/go "$SPACE"
  [ "$(yq -p json -r '.[0].result + " / " + .[1].result + " " + .[1].job' <<< "$output")" = "no match / submit fix-r-1" ]
  [ "$(yq -p json -r '.[1].verify[-1]' <<< "$output")" = "anfs/go" ]
  anfsd match --json --type report.created --space tkj76y3nfx --subject r-2 --data to=file --data package=anfs/pcm "$SPACE"
  [ "$(yq -p json -r '[.[] | .result] | join(" ")' <<< "$output")" = "no match no match" ]
  # nothing written in the temp HOME
  [ ! -e "$T/home/.local/state/anfsd" ]
}

@test "coordinator: claude (06b), and a dispatched claude still loads no settings file" {
  [ "$(yq -r 'select(.coordinator != null) | .coordinator' "$SPACE")" = claude ]
  anfsd match --type report.created --space tkj76y3nfx --subject r-1 --data to=file --data source=anfs/kernel --data package=anfs/pcm "$SPACE"
  [ "$status" -eq 0 ]
  [[ "$output" == *"command: claude -p "*" --setting-sources= --strict-mcp-config "* ]]
}

@test "outcomes: the prompt asks for the verdict line and the test runs' last lines" {
  anfsd match --json --type report.created --space tkj76y3nfx --subject r-1 --data to=file --data source=anfs/kernel --data package=anfs/pcm "$SPACE"
  [ "$status" -eq 0 ]
  p=$(yq -p json -r '.[0].prompt' <<< "$output")
  [[ "$p" == *'`VERDICT: already-fixed: <the commit that fixed it, its sha, and one line>`'* ]]
  [[ "$p" == *'`N passed, N failed, N files, J at a time, Ns`'* ]]
}

@test "post_merge: core's full suite on main after a merge (--slow, --rerun, --no-timing); valid, and no stack entry" {
  anfsd rules --json "$SPACE"
  [ "$status" -eq 0 ]
  [ "$(yq -p json -r '[.[] | .post_merge_error] | unique | join(",")' <<< "$output")" = "" ]
  [ "$(yq -p json -r '.[0].post_merge.core | join(" ")' <<< "$output")" = "packages/anfs/tests/all --slow --rerun --no-timing" ]
  [ "$(yq -p json -r '.[0].post_merge | keys | join(",")' <<< "$output")" = "core" ]
}
