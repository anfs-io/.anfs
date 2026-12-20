# anfs-dev — working on the anfs toolkit

The anfs-dev source (`anfs-io/dev-anfs`): what a person or an agent needs to work on anfs itself,
and nothing a user of anfs needs. Core's AGENTS.md is the reference for the toolkit; this file is
about the tooling around it. It is a source of your own list, `user.yml` (`anfs src add`).

## Layout

- `packages/dev/` — `anfs hooks` and the git hooks,
  `ppm container`, `ppm vm`, `ppm user` (`packages/dev/README.md`; ppm extensions, `home/.local/lib/ppm.d/dev/`,
  linked as one directory, `~/.local/lib/ppm.d/dev`: core's AGENTS.md, "Linking"). Its `tests/` hold
  the bats suites (`bats packages/dev/tests </dev/null`), and the end-to-end round trips: the
  `harness`, `roundtrip`, `roundtrip-macos`, `roundtrip-sources` and the `fixtures/acme` org; and
  `lifecycle`, the onboard, implode, upgrade and hands-off loops on pmm debian-13 guests
  (`LIFECYCLE.md`, with `fixtures/lifecycle`, a user source in its old and new shapes).
- `containers/anfs-test-debian`, `containers/anfs-test-fedora` — the Linux test boxes, pcm services
- `machines/anfs-test-macos` — the macOS test box, a pmm machine; `images/anfs-test-macos`
  is its image, and `images/anfs-dev` a Debian image with the toolkit installed. Both
  build on core's base images with `from:` (core is lower priority, which is the way `from:`
  resolves).
- `spaces/space.yml` — the `anfs-dev` space (`~/spaces/anfs-dev`): wsm clones `anfs-io/docs` into
  it (`docs/`); its dispatch rules, approvals, coordinator and post_merge: (core's full suite on main after a merge).

Moved from core (core 1066363) in plan `dev-source/01-move`.

## Git Hooks

`anfs-dev/dev` ships two git hooks: `pre-commit` creates the manifest of a definition that has none and checks them all, and `pre-push` bumps the patch version of each definition a push changes. A definition is a directory with a manifest named for its kind:

| Directory | Manifest |
|-----------|----------|
| `packages/<p>/` | `package.yml` |
| `containers/<c>/` | `container.yml` |
| `machines/<m>/` | `machine.yml` |
| `images/<i>/` (and `machines/images/<i>/`, images' place before core/pmm 0.15.0) | `image.yml` |
| `stacks/<s>/` | `stack.yml` |

It then refuses the commit if any definition's directory would be left without its manifest (one
deleted on its own, or a definition that predates the hook), or with one that is not a YAML map
(`package.yml`: with `categories`, if present, a list, and `description`, if present, one line of text; checked when `yq` is installed). A
manifest without a `version:` gets `0.1.0`. Files in no definition (`containers/README.md`,
`machines/profiles.yml`) are left alone. The table is `META_KINDS` in `lib/package-meta.sh`: a
new kind is one line.

**Layering** (core AGENTS.md, "Layering"; anfs-6g8un): a repo that declares the rule, with a
`.layering-allow` at its root (core, runtime), gets core's `tests/layering.sh --cached` on the
staged files at commit (the whole index when `.layering-allow` itself is staged), so a commit
that names stack or a harness anew is refused with what was found and how to proceed: define the
contract, or add `<path>:<term> <item-id>` to `.layering-allow`. The checker is the repo's own
`tests/layering.sh` (core, a worktree of it), else the core source's; with none it says so and
the commit goes. Settings, git config (per repo, global, or `git -c` for one commit):
`anfs.layering` `refuse` (default) | `warn` | `off`, and `anfs.layeringCheck`, the checker's path.
A commit's check takes about 0.3s (the whole of core's index: about 1.2s).

**Lockstep repos** (anfs-lje1i): a repo with a `release.yml` at its root (core) is released as
one, its version the release's (`0.50.0`), and after a release main carries the next minor's
pre-release. `pre-push` there raises `release.yml` on every push that changes anything
(`0.50.0` -> `0.51.0-dev.1` -> `0.51.0-dev.2`, `meta_next_dev`) and sets each definition the push
changed to that same version, so a version names the push it came with and ppm orders it
(core's `lib/anfs/version.sh`: semver, a pre-release below its release). `release.yml` raised in
the range (a release, set by hand with every definition) is kept, and a definition that was
missed takes its version. A repo without `release.yml` (stack, yours) keeps the patch bumps, and
a `-dev` version there is left alone. The files live in the package at
`packages/dev/home/.config/git/ppm-hooks/` and are stowed to `~/.config/git/ppm-hooks/`.

`anfs hooks` (the package's `anfs-hooks`) wires them up, because **git does not carry hooks
through a clone** — so this is an install step, not repo content:

```
anfs hooks status [--all] [repo...]
anfs hooks install [--all] [repo...]
anfs hooks uninstall [--all] [repo...]
```

With no repo names it acts on the active sources of the system list (`system.yml`) and the source
the `dev` package was installed from (found from where the stowed hooks really live); `--all` adds
the active ones of your `user.yml`. The lists are read through anfs (`lib/anfs/sources.sh`), never
by hand; an inactive source (`active: false`) is wired only by name, and `uninstall --all` takes
the hooks out of every one.
The package's `post_install` runs `anfs hooks install`, and its `post_remove` runs
`anfs hooks uninstall --all`. Re-run `anfs hooks install` after `anfs src add`, since `post_install`
can't know about a repo added later. `anfs work new` (core/anfs's since anfs-7834) wires the hooks
into a job's worktrees itself.

How it is wired, and why:

- Each repo gets **`core.hooksPath` set locally**, pointed at the stowed directory. Pointing at
  the stowed path (not into the package) means editing a hook takes effect in every repo at once,
  and a higher-priority layer can override a single hook file through stow.
- **Never set `core.hooksPath` globally.** A global value applies to every repo on the machine
  *and* suppresses each repo's own `.git/hooks`, which would silently disable husky/lefthook/
  overcommit in unrelated projects. `init.templateDir` is no good either: it copies at
  `git init`/`clone` only, isn't retroactive, and the copies go stale.
- `core.hooksPath` replaces a repo's `.git/hooks` wholesale, so `anfs hooks install` warns when
  the repo already has real hooks there, and leaves a `core.hooksPath` it didn't set alone.
  `uninstall` only unsets the value it wrote.
- A `core.hooksPath` pointing at a missing directory is harmless — git finds no hooks and commits
  normally — so a leftover setting can never block a commit.

The bump happens **at push time**, once per push. For each branch pushed, `pre-push` takes the range from the remote's ref to the pushed commit (a new branch: from where it meets the remote's `HEAD`, else `main`/`master`) and bumps the patch level of each definition with a file changed in it whose version is still the one the remote has. A definition new in the range, a version already raised in it (by hand, or by the last bump), and one that isn't `N.N.N` are left alone; a repo that tracks nothing of the remote gets no bumps, so a new definition goes out at `0.1.0`.
The bumps are one commit on HEAD, `versions: <definition> <version>, ...` (a package by its name, the rest by their path), and the hook then **refuses the push** with `bumped: push again`; the same command pushes again with the bump in it. Refusing rather than pushing from inside the hook keeps git's own push the only one, so its output and exit status mean what they say.
Only a push of HEAD is bumped: another branch that needs one is refused, to be pushed from where it is checked out. A manifest with changes of its own is refused too (commit or stash it). Other staged and unstaged work stays as it is: the commit takes only the manifests. `git push --no-verify` skips the hook.
Because the range is what the remote has, a rebase, an amend or main pushed before a job's branch was rebased onto it needs nothing by hand: the next push compares against the remote as it is.

`lib/package-meta.sh` next to the hooks is deliberately standalone — it uses `sed` rather than
`yq` so a hook never depends on ppm's environment, and it stays out of `~/.local/lib/ppm.d/dev/`
(what ppm sources) because its `meta_*` names would share a namespace with `packages.sh`'s.

## The Round Trips and the Test Boxes

End to end, on a fresh Linux box:

```
packages/dev/tests/roundtrip [debian|fedora] [source...]
    # install.sh, ppm install stack/pi, anfs install acme (or the named sources), checks,
    # anfs implode, then $HOME diffed against its pre-install state
```

On macOS (Apple silicon), in a tart VM from `ppm vm build macos`'s vanilla base:

```
packages/dev/tests/roundtrip-macos [--all]
    # the same sequence on a Mac with no Homebrew or CLT: install.sh installs both. Checks the CLT,
    # /opt/homebrew, a cask (acme/acme-mac), the bash floor under /bin/bash, and with --all the
    # login-shell guard (stack/bash makes Homebrew's bash the login shell; implode --all refuses)
```

pcm cannot run containers in the macOS VM: a macOS guest gets no nested virtualization, so the
podman machine cannot start (the check is that pcm reports it and implode leaves nothing).

- `packages/dev/tests/harness` builds and runs the same boxes as `ppm container` (this source's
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
  under `anfs work run`, by default the directory the running anfs-dev checkout is in. Of core,
  stack and anfs-dev, one the root does not hold is the installed source (`roundtrip-sources`).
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

`anfs-dev/dev` provides the throwaway machines to validate them on. `ppm container` (Debian, Fedora; the
boxes are pcm services, `containers/anfs-test-<distro>`) and
`ppm vm` (macOS on Apple silicon; the boxes are pmm machines, `machines/anfs-test-<target>`, from
the image of the same name on the tart backend) share one contract: two test users, `owner` (sudo with
a password) and `other` (none), and the host's source repos mounted **read-only at `/src/<alias>`**,
so a box tests the working tree rather than the pushed repos. `ppm user` makes a throwaway user on
the host instead, which is the cheapest way to exercise the non-owner Homebrew path.

Both harnesses, and the round trips, run `bash /src/core/install.sh --sources /src`: install.sh's
own option links core and every source its lists name from `/src/<alias>` instead of cloning
GitHub's, and `anfs src update` never pulls a linked source (core AGENTS.md, "Your Customization
Repo"; the docs' `units/setup/07`). Nothing is linked or written ahead of it. The round trips then
add the other mounted sources (anfs-dev, acme, a job's others) with `anfs src add /src/<alias>` and
`anfs src update`, as a person would; `ppm container|vm install` add none.

`ppm vm` differs from `ppm container` in four places, each forced by the platform rather than by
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
