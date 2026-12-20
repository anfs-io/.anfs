# dev — working on the toolkit

Install this package when you are changing the toolkit itself rather than using it. It adds
commands for testing installs on machines you can throw away, and wires up the git hooks that
version packages. `anfs work` (jobs in their own git worktrees) is core/anfs's (anfs-7834: anfsd's
dispatch needs it on every host); its docs are core's `packages/anfs/README.md`, "Jobs: anfs work".

```bash
anfs src add git@github.com:anfs-io/dev-anfs anfs-dev
ppm install anfs-dev/dev
```

`anfs hooks` is an executable (`~/.local/bin/anfs-hooks`) that anfs runs for a command it does not
declare itself (core's "commands from packages": `anfs help` lists it under "From packages"). `ppm container`, `ppm vm` and `ppm user`
are still ppm commands, extensions in `~/.local/lib/ppm.d/dev/` (one directory link, core's "Linking"). Run any of them for its usage.
What follows is what each one is for and when to reach for it.

## Working on the toolkit

Work on the toolkit is done in jobs (`anfs work`, core/anfs), never in the checkouts under
`~/.local/share/anfs/sources/`: those are the live install and stay on main. A job's isolation
variables (`anfs work env`) are what this package's round trips and the harness read:
`ROUNDTRIP_SRC_ROOT`, `ANFS_WORK_NUMBER` (the boxes' names), `PMM_SOCK_DIR`, `TMPDIR`; and
`roundtrip-macos` takes the host-wide tart lock (`$ANFS_STATE_HOME/work/tart.lock`). The rest is
core's `packages/anfs/README.md`, "Jobs: anfs work".

The tests of this package: `bats packages/dev/tests/<file>.bats </dev/null`. They run against a
core checkout: `$ANFS_CORE_DIR`, else the `core` beside this checkout (a job's layout), else the
installed one.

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
`/src/<alias>` (pcm's `anfs-sources` mount set), so the box tests your **working tree** — edits
show up without committing. The boxes run privileged so podman works inside them, and that is
declared in their definitions with the reason. Snapshots make the expensive part reusable:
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

`anfs hooks` points a repo's `core.hooksPath` at the hooks this package stows: `pre-commit` keeps every definition's manifest in place and every package's shell snippet in a band directory (`home/.config/<sh|zsh|bash>/<band>/<file>`, ADR anfs-001); in a repo with a `.layering-allow` at its root (core, runtime), refuses a commit that names stack or a harness anew (core's `tests/layering.sh` on the staged files; `git config anfs.layering warn` or `off` to lower it), and `pre-push` bumps the patch version of each definition a push changes.

This is an install step rather than repo content because **git does not carry hooks through a
clone** — a hook committed to a repository does nothing for whoever clones it. So the hook files
ship in a package, get stowed once, and each repo is pointed at the stowed copy. Editing a hook
then takes effect everywhere at once, and a higher-priority repo can override a single hook file
through the same stow layering as any other file.

The setting is always written per repo, never globally. A global `core.hooksPath` applies to every
repository on the machine *and* suppresses each one's own `.git/hooks`, which would silently
disable husky, lefthook or overcommit in unrelated projects.

The version bump happens **at push time**: `pre-push` bumps each definition changed since what the remote has, unless its version was raised already, commits the bumps as one `versions: ...` commit and refuses the push with `bumped: push again`. Push again and it goes, bump included. A rebase or an amend needs nothing by hand, and `git push --no-verify` skips it. A repo released in lockstep (core: a `release.yml` at its root, anfs-lje1i) is bumped as one: a push raises `release.yml` to the next pre-release (`0.50.0` is followed by `0.51.0-dev.1`, then `0.51.0-dev.2`) and gives each definition it changed that version; one without `release.yml` (stack, yours) keeps the patch bumps. The details are in anfs-dev's AGENTS.md, "Git Hooks".

Because hooks are wired per repo, `anfs hooks install` has to be re-run after `anfs src add` — this
package's install hook cannot know about a repo you add later.
