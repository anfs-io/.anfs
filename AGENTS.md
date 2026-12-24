
The anfs source (`anfs-io/.anfs`): the default source of the organisation anfs (anfs-t0r8s), what a
person or an agent needs to work on anfs itself, and nothing a user of anfs needs. Core's AGENTS.md
is the reference for the toolkit; this file is about the tooling around it. Every machine has
the organisation anfs (the tool's own list names it), so this repo is the source `anfs/anfs`,
checked out at `~/.local/share/anfs/sources/anfs/anfs`. Its `organization.yml` (at the top) is the
organisation's declaration: `name: anfs` and its sources, `anfs` (this repo), `kernel`
(anfs-io/system) and `extensions` (anfs-io/stack).

## Layout

- `packages/dev/` — the builder package (anfs-x11ls): `anfs tool` (new, check), `anfs callback list`
  and `anfs hook` (anfs-<name> commands on core's libraries: tool.sh, callbacks.sh, git-hooks; the
  git hooks themselves are core's: core AGENTS.md, "Git hooks"; `packages/dev/README.md`). Its `tests/` hold
  the bats suites (`bats packages/dev/tests </dev/null`), and the end-to-end round trips: the
  `harness`, `roundtrip`, `roundtrip-macos`, `roundtrip-sources` and the `fixtures/acme` org; and
  `lifecycle`, the onboard, implode, upgrade and hands-off loops on pmm debian-13 guests
  (`LIFECYCLE.md`, with `fixtures/lifecycle`, a user source in its old and new shapes).
- `containers/anfs-test-debian`, `containers/anfs-test-fedora` — the Linux test boxes, pcm services
- `machines/anfs-test-macos` — the macOS test box, a pmm machine; `images/anfs-test-macos`
  is its image, and `images/anfs-dev` a Debian image with the toolkit installed. Both
  build on core's base images with `from:` (core is lower priority, which is the way `from:`
  resolves).
- `spaces/space.yml` — the `anfs` space (`~/spaces/anfs`): wsm clones `anfs-io/docs` into
  it (`docs/`); its dispatch rules, approvals, coordinator and post_merge: (core's full suite on main after a merge).

Moved from core (core 1066363) in plan `dev-source/01-move`.

## Git Hooks

The git hooks are core's since anfs-s1gc3 (core AGENTS.md, "Git hooks"): a runner,
`~/.local/lib/anfs/git-hooks`, that a repo points its own `core.hooksPath` at (`anfs hook
install <repo>`, this source's anfs/dev), and each package's piece, `~/.local/lib/anfs.d/<package>/hooks/`.
What this package's hooks did is there now:

- the manifests (`ANFS_META_KINDS`, core's `lib/anfs/meta.sh`, was `META_KINDS` in
  `lib/package-meta.sh`), the bands and the layering check: anfs/core's pre-commit piece;
- the lockstep bump (a release's `X.Y.0-dev.N`): anfs/vrm's pre-push piece, `vrm bump`, in a repo
  a release resource names as a part (core's `releases/anfs/release.yml`: events, runtime, core),
  replacing the root `release.yml`;
- patch bumps: anfs/core's pre-push piece, only where a repo asks (`git config anfs.bump patch`:
  stack and your own repo, if you want them bumped).

dev 0.5.0 ships no hooks. A repo still on the old `~/.config/git/ppm-hooks` is moved to the runner
by `anfs hook install <repo>` (and by `agm work new` for a job's worktrees).

## The Round Trips and the Test Boxes

End to end, on a fresh Linux box:

```
packages/dev/tests/roundtrip [debian|fedora] [source...]
    # install.sh, ppm install anfs/pi, stm install acme (or the named sources), checks,
    # anfs implode, then $HOME diffed against its pre-install state
```

On macOS (Apple silicon), in a tart VM from `pmm image build anfs-test-macos`'s vanilla base:

```
packages/dev/tests/roundtrip-macos [--all]
    # the same sequence on a Mac with no Homebrew or CLT: install.sh installs both. Checks the CLT,
    # /opt/homebrew, a cask (acme/acme-mac), the bash floor under /bin/bash, and with --all the
    # login-shell guard (anfs/bash makes Homebrew's bash the login shell; implode --all refuses)
```

pcm cannot run containers in the macOS VM: a macOS guest gets no nested virtualization, so the
podman machine cannot start (the check is that pcm reports it and implode leaves nothing).

- `packages/dev/tests/harness` builds and runs the same boxes as pcm does (this source's
  `containers/anfs-test-<distro>/Containerfile`) with podman alone, so changing anfs — pcm
  included — can never break the thing that tests it. `--nested` runs the box privileged with
  `/dev/fuse`, which is what rootless podman inside it needs (pcm's containers really start in
  the round trip).
- `--all` holds `$HOME` to the stricter standard of `anfs implode --all`, and `--scratch` starts
  from a bare image so install.sh installs Homebrew itself (and `--all` must remove it).
- `packages/dev/tests/fixtures/acme` is a stand-in org source with every kind: a package depending on
  another source's, a container, a skill, and two spaces.
- The round trip starts from a `bootstrap` snapshot (Homebrew, yq, mise; passwordless sudo),
  built on first use, and tests a copy of the checkouts in `ROUNDTRIP_SRC_ROOT`: a job's directory
  under `agm work run`, by default the directory the running anfs checkout is in. Of core,
  stack and anfs, one the root does not hold is the installed source (`roundtrip-sources`).
- Anything the diff reports is a tool writing outside its own directories, or an implode missing
  it. What implode keeps on purpose (Homebrew and its caches, mise's tools, podman's storage,
  GitHub's host keys, space contents) is listed in the script's `IGNORE_RE`.

The lifecycle loops, on fresh pmm `debian-13` arm64 guests (`packages/dev/tests/LIFECYCLE.md`: the
commands, the durations, what a run leaves):

```
packages/dev/tests/lifecycle [--local] [--all] [--keep] [--out DIR] [onboard|reinstall|upgrade|remote...]
    # onboard (curl | bash --repo, the stack), reinstall (implode, what it left, onboard again),
    # upgrade (core and stack at 2026-11-29, then bp1's path), remote (over ssh, no sudo: each
    # need reported as exit 77, never prompted); a pass/fail table with times, and the snags
```

Its host-side logic is `lifecycle.bash`, tested with no VM by `lifecycle.bats`.

This source's resources are the throwaway machines to validate them on, run by their own tools:
the Linux boxes (Debian, Fedora) are pcm services, `containers/anfs-test-<distro>`, and the macOS
box (Apple silicon) a pmm machine, `machines/anfs-test-macos`, from the image of the same name on
the tart backend. They share one contract: two test users, `owner` (sudo with
a password) and `other` (none), and the host's source repos mounted **read-only at `/src/<subdir>`** (the sources dir's layout:
`/src/anfs/kernel`, `/src/<org>/anfs`),
so a box tests the working tree rather than the pushed repos.

An install in a box, and the round trips, run `bash /src/anfs/kernel/install.sh --sources /src`: install.sh's
own option links core and every source its lists name from `/src/<subdir>` instead of cloning
GitHub's, and `anfs source update` never pulls a linked source (core AGENTS.md, "Your Customization
Repo"; the docs' `units/setup/07`). Nothing is linked or written ahead of it. The round trips then
add the other mounted organisations (acme, a job's others): `/src/<org>/anfs` linked at
`sources/<org>/anfs`, then `anfs organization add <org> --resolve auto` (a linked source is never
cloned or pulled) and `anfs source update`. By hand:

```
pcm up anfs-test-debian
pcm exec anfs-test-debian -u owner -- bash /src/anfs/kernel/install.sh --sources /src
pmm up anfs-test-macos; pmm shell anfs-test-macos -u owner
    # in the guest: echo owner | sudo -S -v (no tty over ssh for install.sh's sudo prompt), then the same line
```

`pcm snapshot create` / `pcm reset` and `pmm snapshot create` / `pmm reset` keep a box at a point
(Homebrew installed, say) and go back to it in seconds.

A container reaches everything but the kernel and a session: no systemd services, no login shell
sourcing the rc files, no `chsh` or `/etc/shells`, no NFS or KVM. The macOS VM reaches those, and
the paths that exist only on macOS and run once on a new machine: the Xcode CLT, the Homebrew
prefix and its ownership, `sysadminctl`, casks. Its image is vanilla (no Homebrew, no CLT) so a
run exercises all of install.sh; a cold install (~3 min) is paid once, and a snapshot (an APFS
clone) starts the next run in about ten seconds.

The macOS box differs from the Linux ones in four places, each forced by the platform rather than by
taste (the first two live in the image, `images/anfs-test-macos/provision/10-provision.sh`; the
second two in the tart backend: pmm's `tart.sh`, and its machine and snapshot code over it):

- **`/src` comes from `/etc/synthetic.conf`**, realized at boot. tart mounts shares under
  `/Volumes/My Shared Files/<name>`, and `collect_repos` splits source lines on whitespace, so a
  path with spaces is unusable; `/` is read-only, so the link cannot be made directly.
- **A snapshot recreates the box rather than restarting it.** `tart clone` of a stopped VM captures
  its state correctly, but the restarted original has been observed to come back without those
  writes. The tart backend (`_tart_shutdown`) also shuts the guest down from inside and waits, because `tart stop` can
  return while writes are still buffered and the clone then catches an older APFS checkpoint.
- **Provisioning raises sudo's `timestamp_timeout`.** `_system_sudo` primes the cache then uses
  `sudo -n`, but macOS defaults to 5 minutes with per-tty tickets and there is no tty over ssh, so
  a cold run outlives it. The password stays — the prompt is part of what is being tested.
- **ssh re-parses the remote command line** where `podman exec` passes argv straight through, so
  multi-word values travel as env vars, not positional arguments.
