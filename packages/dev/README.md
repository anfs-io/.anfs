# dev — working on the toolkit

Install this package when you are building the toolkit rather than using it: a consumer's
machine has none of it, so its `anfs -h` stays short (anfs-x11ls). It adds the builder's commands,
each an `anfs-<name>` that `anfs <name>` runs (core AGENTS.md, "From packages"), on core's
libraries, and commands for testing installs on machines you can throw away.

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

`ppm container`, `ppm vm` and `ppm user` are ppm commands, extensions in `~/.local/lib/ppm.d/dev/` (one directory link, core's "Linking"). Run any of them for its usage.
What follows is what each one is for and when to reach for it.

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

## Three Ways to Test an Install

ppm's riskiest code is the part that runs once, on a machine that has nothing: prerequisites,
Homebrew, the first stow. That is exactly the code you cannot test on your own workstation, because
your workstation is already set up. So this package offers three kinds of throwaway machine, and
the differences between them are the whole point:

| | Isolation | Cost | Reaches |
| --- | --- | --- | --- |
| `ppm user` | a second user on **your** machine | seconds | user-level install, a second user against your Homebrew |
| `ppm container` | a Debian or Fedora container | seconds | everything except the kernel and the session |
| `ppm vm` | a full macOS guest | ~11s from a snapshot | everything, including login shells |

**`ppm user`** creates a throwaway user, runs the installer as them and logs you in. It is the
cheapest way to see what a *second* user experiences — the non-owner Homebrew path in particular —
but it shares your machine, so it proves nothing about a bare one.

**`ppm container`** is the workhorse. The boxes are ordinary pcm services, this source's
`containers/anfs-test-debian` and `anfs-test-fedora`. Each has two test users (`owner`, who has
sudo with a password, and `other`, who has none) and every source repo mounted read-only at
`/src/<subdir>` (pcm's `anfs-sources` mount set: `/src/anfs/kernel`, `/src/<org>/anfs`), so the box tests your **working tree** — edits
show up without committing. The boxes run privileged so podman works inside them, and that is
declared in their resources with the reason. Snapshots make the expensive part reusable:
install Homebrew once, `ppm container snapshot debian brew`, and every later
`ppm container reset debian brew` starts from there in seconds. `ppm container` itself only adds
what is about anfs (`install.sh --sources /src`, its own option for local checkouts); the rest is
`pcm up|shell|snapshot|reset anfs-test-<distro>`.

What containers cannot reach is the reason the third row exists: no systemd services, no login
sessions (so nothing that `chsh` touches, and no rc files being sourced for real), no kernel
features like NFS or KVM. And nothing on that list covers macOS at all, which is where ppm's most
fragile paths live — Xcode Command Line Tools, the Homebrew prefix, `sysadminctl`, `/etc/shells`.

**`ppm vm`** is the macOS answer, and deliberately the same motion: the same subcommands, the same
two users, the same read-only `/src` mounts, so a change is tested on macOS the way it is tested on
Debian. It needs Apple silicon, because that is where macOS guests can run at all, and `tart`:

```bash
brew trust --formula openai/tools/softnet && brew install openai/tools/tart
```

Building the base box downloads a stock macOS image (~25GB, once) and provisions it. The image is
deliberately a *vanilla* one with no Homebrew and no Xcode Command Line Tools, so a run against it
exercises the whole of `install.sh` — the part that only ever executes on a machine that has
nothing, and the part most likely to break.

Snapshots are what make that affordable. They are APFS copy-on-write clones, so a cold install
(~3 min, most of it Homebrew and the CLT) is paid once and every later run starts from the snapshot
in about ten seconds.

## Why a VM and Not Another Container

Containers share the host kernel and never start a session, so three things ppm does are invisible
to them: a login shell actually sourcing the rc files and mise activation, `chsh` and `/etc/shells`,
and anything a service manager runs. On top of that, none of ppm's macOS-specific code exists on
Linux at all — the Xcode CLT, the Homebrew prefix and its ownership, `sysadminctl`. Those paths had
no test before `ppm vm`, and they are the ones that run exactly once on a new machine, where a
failure is most expensive.

The design findings behind the implementation — why `/src` has to come from `synthetic.conf`, why a
snapshot recreates the box instead of restarting it, why sudo needs a longer timestamp on a
headless box — are recorded in [anfs-io/docs](https://github.com/anfs-io/docs).

## Git Hooks

They are core's now: the runner `~/.local/lib/anfs/git-hooks`, wired into a repo by `anfs hook
install <repo>` (anfs/dev), and each package's piece in `~/.local/lib/anfs.d/<package>/hooks/`.
Upgrading from dev 0.4.0 takes its hooks (`~/.config/git/ppm-hooks`) away; run `anfs hook
install <repo>` for each repo that used them, which moves it to the runner.
