# dev — working on the toolkit

Install this package when you are building the toolkit rather than using it: a consumer's
machine has none of it, so its `anfs -h` stays short (anfs-x11ls). It adds the builder's commands,
each an `anfs-<name>` that `anfs <name>` runs (core AGENTS.md, "From packages"), on core's
libraries.

| Command | What |
| --- | --- |
| `anfs tool new <name>` | a new tool to the standard (core's `lib/anfs/tool.sh`, its `tool/template`) |
| `anfs tool check <package>...` | the standard's mechanical rules: CHECK STATUS DETAIL (the anfs-tool skill has the rest) |
| `anfs tool bench [package...]` | the benchmark set a release's gate times (core's `lib/anfs/bench.sh`: each tool's `-h`, a package's `bench/run`), by hand: its rows on stdout and only they, BENCHMARK SIZE MS (piped, TSV to redirect; `--header` a first line of the keys; `--json`); on stderr each row against the last release's of this host (`vrm perf anfs --last`): over +20% warn, over +100% fail (exit 1). Writes nothing but its fixtures (`~/.cache/anfs/bench`): a history is appended by its release alone (vrm's freeze). No package: the kernel's, minutes; `--sizes 1000` for a quick one |
| `anfs callback list` | who listens to which tool's callbacks (core's `lib/anfs/callbacks.sh`) |
| `anfs hook status\|install\|uninstall [repo...]` | core's git hook runner wired into a repo through its own `core.hooksPath`, never the global one; a repo is a source's id (`anfs/kernel`), a label one organisation alone has, or a path; `ANFS_HOOKS_REPOS` (in `anfs.local.env`) the repos it wires when none is named; a repo with a hooksPath of its own is left alone, one on dev 0.4's `~/.config/git/ppm-hooks`, or on a runner no longer there (status: missing; core moved), is moved |

Jobs (one piece of work in its own git worktrees) are agm's: `agm work`, core's
`packages/agm/README.md`.

```bash
anfs source update anfs/anfs   # the organisation anfs's default source (anfs-io/.anfs), beside anfs/kernel and anfs/extensions
ppm install anfs/dev
```

## Working on the toolkit

Work on the toolkit is done in jobs (`agm work`, anfs/agm), never in the checkouts under
`~/.local/share/anfs/sources/`: those are the live install and stay on main. A job's isolation
variables (`agm work env`) are what this package's round trips and the harness read:
`ROUNDTRIP_SRC_ROOT`, `ANFS_WORK_NUMBER` (the boxes' names), `PMM_SOCK_DIR`, `TMPDIR`; and
`roundtrip-macos` takes the host-wide tart lock (`$ANFS_STATE_HOME/work/tart.lock`). The rest is
core's `packages/agm/README.md`, "Jobs: agm work".

The tests of this package: `bats packages/dev/tests/<file>.bats </dev/null`. They run against a
core checkout: `$ANFS_CORE_DIR`, else the `core` beside this checkout (a job's layout), else the
installed one (`~/.local/share/anfs/sources/anfs/kernel`).

## The Test Boxes

The throwaway machines an install is tested on are this source's resources, run by their own
tools: the Linux boxes are pcm services (`containers/anfs-test-debian`, `anfs-test-fedora`), the
macOS box a pmm machine (`machines/anfs-test-macos`, tart, Apple silicon). Each has two test users,
`owner` (sudo with the password `owner`) and `other` (none), and the host's sources mounted
read-only at `/src/<subdir>`, so a box tests the working tree. Installing in one is install.sh's
own option, `--sources /src` (core and the lists' sources linked from the mounts, never pulled):

```bash
pcm up anfs-test-debian
pcm exec anfs-test-debian -u owner -- bash /src/anfs/kernel/install.sh --sources /src
pcm snapshot create anfs-test-debian brew      # pcm reset anfs-test-debian brew goes back to it

pmm up anfs-test-macos                         # pmm image build anfs-test-macos first (~25GB, once)
pmm shell anfs-test-macos -u owner             # then: echo owner | sudo -S -v; bash /src/anfs/kernel/install.sh --sources /src
```

anfs/anfs's AGENTS.md, "The Round Trips and the Test Boxes", has what each reaches and why macOS
needs a VM.

## Git Hooks

They are core's now: the runner `~/.local/lib/anfs/git-hooks`, wired into a repo by `anfs hook
install <repo>` (anfs/dev), and each package's piece in `~/.local/lib/anfs.d/<package>/hooks/`.
Upgrading from dev 0.4.0 takes its hooks (`~/.config/git/ppm-hooks`) away; run `anfs hook
install <repo>` for each repo that used them, which moves it to the runner.
