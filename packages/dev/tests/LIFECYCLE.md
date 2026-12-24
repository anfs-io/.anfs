# The lifecycle loops

`lifecycle` proves the toolkit's lifecycle on throwaway pmm VMs before it is relied on on real
hosts (docs item anfs-khyn; prompted by bp1's upgrade, anfs-jw4h). Each loop starts a fresh
`debian-13` arm64 guest, runs non-interactively end to end, and ends in one table: a row per step
with its time, a TOTAL per loop, then the snags, one line each, ready to file.

| Loop | What it does | Proves |
| --- | --- | --- |
| `onboard` | `curl … install.sh \| bash -s -- --repo <lcuser>` on a bare guest, then `stm install -y lc-base` | a new host resolves: no package gone or outdated, lcuser in machine.yml and its organization.yml linked, the stack installed, its skill linked, the agent runs, no dangling link |
| `reinstall` | onboard, `anfs implode -y`, then onboard again | what implode left (files and links in `~`, system paths, user and system units, running processes, apt packages, `brew leaves`, casks), `~/.ssh` untouched, and the second onboard's result the same as the first's |
| `remote` | onboard and implode over `ssh` (BatchMode, no tty, stdin `/dev/null`) as `agent`, a user with no sudo at all | every sudo need ends the run with exit 77 and says what it needs, never a prompt or a hang; a person (root, through pmm) does what it names and the run goes on (one round each); the session survives implode, and whether implode took the agent (claude) with it (info: it does, stack/claude goes with the rest) |

The user source, `lcuser`, is `fixtures/lifecycle/` (its README): built on the host into a git
repo and copied to the guest's `/var/tmp/anfs-lifecycle/lcuser.git`, so no credentials are
needed. It is given as `file:///var/tmp/anfs-lifecycle/lcuser.git`, a git URL, so anfs clones it
and pulls it as it would GitHub's: a bare repository's path would be linked as a local source with
no files in it (core 0.38.4 refuses one, naming its file:// URL). GitHub's core and stack are
reached anonymously (they are public). In `remote`, install.sh before core 0.38.4 asks for the
Homebrew prefix again after a person made it for `agent`; the loop then has the person run
Homebrew's installer as `agent` and records a snag.

## Running it on Sapphire

Needs pmm (anfs/pmm, which brings qemu), about 15 GB free per machine at once (its disk grows to 40G at most) (a loop's machine is
removed when it passed), and the guest's network (GitHub, Homebrew, Debian's mirrors, npm).
Never run on a host short of disk; the loops run one after another, one machine at a time (two
while reinstall reuses onboard's).

```bash
# once: anfs at the commit that has lifecycle (a pull: through sapphire-main)
anfs source update anfs
# once: the base image, a download of Debian's cloud image and a boot (~5 min)
pmm image build debian-13
pmm image ls debian-13                     # built, arm64

cd ~/.local/share/anfs/sources/anfs/anfs
out=~/lifecycle-$(date +%Y%m%d-%H%M)
packages/dev/tests/lifecycle --out "$out" 2>&1 | tee "$out.log"     # all three, ~1.5-2.5 h
```

One loop alone, or several, in the order given:

```bash
packages/dev/tests/lifecycle onboard            # ~25-35 min
packages/dev/tests/lifecycle reinstall          # ~45-60 min alone; ~20-30 min after onboard (its machine)
packages/dev/tests/lifecycle remote             # ~35-50 min
packages/dev/tests/lifecycle --keep remote      # keep the machine to look around: pmm up anfs-lc-remote; pmm shell anfs-lc-remote
packages/dev/tests/lifecycle --all reinstall    # implode --all, held to its stricter standard
```

The durations are estimates (an M-series host, a fast link; most of the time is Homebrew, apt and
npm), not yet measured: the first run's table is the measurement, and this section takes its
numbers. Each install or implode step has an hour (`LIFECYCLE_INSTALL_TIMEOUT`), each
boot, copy or pull 15 minutes (`LIFECYCLE_STEP_TIMEOUT`), each check 3 (`LIFECYCLE_CHECK_TIMEOUT`);
a step that hits its limit is killed whole and is `TIMEOUT` (a prompt nobody saw, or a hang).

Testing a job's unpushed trees instead of GitHub's main (`install.sh --sources`, as the round trips
do):

```bash
agm work run <job> anfs -- packages/dev/tests/lifecycle --local onboard reinstall
```

## What a run leaves

`--out DIR` (default a new `$TMPDIR/anfs-lifecycle.*`):

| File | |
| --- | --- |
| `results.tsv` | loop, step, result (`pass`, `fail`, `timeout`, `skip`, `info`), seconds, note: the table's rows. A step's own timeout is always a `timeout` row (exit 124); a step whose log was silent for its last minute or more (`LC_QUIET_MIN`, 60 s) says `quiet for its last Ns`: the time went to a wait after its last line, not to the work its log shows |
| `snags.txt` | one line per snag: a step that failed or timed out, a warning a step printed, each thing implode left or deleted. File each: `dsm new item --kind bug --unit <unit> "<line>"` |
| `logs/<loop>/NN-<step>.log` | each step's output |
| `<loop>-before.state`, `*-after-implode.state` | the guest's state (lifecycle.bash, `LC_STATE_SCRIPT`) |
| `<loop>-leftovers.tsv` | the diff, a class per line: `left` (fails), `deleted` (fails), `kept` (implode keeps it on purpose: Homebrew and yq, mise, mise's tools, podman's storage, GitHub's host keys, spaces), `review` (system software and its units, repositories and keys: install.sh's prerequisites and the distro's podman stay with the system, with the user units and processes podman's apt dependencies bring (dbus, gpg-agent, keyboxd, dirmngr, podman-*, catatonit) and netavark's units with the system wants directories they are linked into (`default.target.wants`, `firewalld.service.wants`); and, marked `(gone)`, what the system removed meanwhile (apt-listchanges's timer link); read them). The test's own processes (curl) and its ssh session's `session-N.scope` are not counted; Homebrew's `~/.config/homebrew/trust.json` and its `.lock` are `kept`. Empty `~/.config/systemd/user/*.target.wants`, `~/.config/systemd/user` and `~/.config/systemd` stay `left`: core's unit removal prunes them (anfs 0.39.3, podman 0.3.2) |
| `*.fp` | the fingerprints reinstall compares (packages, stacks, skills, sources, `~/.config/anfs`, user units) |

Machines are `anfs-lc-<loop>` (`anfs-lc-<n>-<loop>` in a job): removed when their loop passed,
kept stopped when it did not (or with `--keep`), with their commands printed.

## Not covered

- `ppm check` (anfs-f1sx) does not exist yet: a `skip` row, and the checks it would make are done
  by hand meanwhile; when it exists the loops run it.
- The Mac path (a macOS guest, anfs-test-macos) is `roundtrip-macos`'s for now.
- `remote` drives the guest over ssh as an agent would, but runs no coding agent in it (that needs
  its credentials); it checks the agent is installed and runs, and what implode does to it.
- The tests of the host-side logic, no VM: `bats packages/dev/tests/lifecycle.bats </dev/null`.
