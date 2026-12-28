# The anfs/technical space

`~/.local/share/anfs/organizations/anfs/spaces/technical`: the space where anfs itself is worked on, in the
organisation anfs (its root space `anfs` above it; `anfs/marketing` beside it).
Its `space.yml` (this directory's, in the anfs source, anfs-io/.anfs) says what is in it.

- **Clones**: `docs` (the space's document store: `dsm` its records and documents, `wim` its items
  and units; the `dsm`, `wim` and `agm` skills), `runtime`, `events`, `sdk`, `homebrew-tap`,
  `infra` (`website` is anfs/marketing's). wsm clones them here and never pulls them.
- **Sources, linked in** (`source:` entries, anfs-mtsyn): `kernel`, `extensions` and `anfs` (the
  sources `anfs/kernel`, `anfs/extensions` and `anfs/anfs`, this one, `anfs-io/.anfs`) are links to
  `~/.local/share/anfs/sources/anfs/<label>`, the clones the installed tools run from
  (`anfs source ls`). One clone each, two paths: work in either; agm's
  guard covers both and dsm counts both. Pull with `anfs source pull`, push with `anfs source push`. Never
  delete, move or re-clone through a link: `wsm remove` takes the link, never the clone.
- **Searching into the sources**: `rg` and `find` do not follow links. From the space's root, `rg
  -L <pattern>` and `find -L . -name ...` search into `kernel`, `extensions` and `anfs` too; without
  `-L` they see the clones only.
- **The words**: use the glossaries' terms, never a word they avoid: consumers' in
  `kernel/docs/concepts/glossary.md`, developers' in `docs/GLOSSARY.md` (each term in one). A new or
  changed term goes through the `domain-modeling` skill, settled by the person.
- **Work** happens on a branch, in a job's worktrees (`~/.local/share/anfs/organizations/anfs/jobs/<job>`): every repository's
  default branch is guarded (agm's guard: the `agm` skill).
- **Never choose a directory** (anfs-61j5z Q7): where every activity's files go is the paths
  register's (`anfs path list`). A job's worktrees are `agm job path <job> [repo]`, what it throws
  away `agm job path <job> scratch -p`, a test VM's pmm project `$(agm job path <job> vms -p)/<name>`
  (never `gui: window`: `vnc` at most); anything else `anfs path show <activity>`. No `~/work/`,
  `~/scratch/` or a directory of an agent's own naming.
- **What a person uses ships as the command, then its ui** (the person, 2026-12-22): build the
  feature in the CLI first (the tool's commands, tested), then the ui plugin on top of it, which
  only calls the CLI through RPC (read and write methods with their grants), never its own logic.
  The person then tests it end to end in the ui. Most end-user features follow this (psm search
  and install, anfs-bk802; organising spaces, anfs-veglg).
- **A bug report** (a message to this space's coordinator: `agm message ls`, sent with `agm
  message send --to anfs/technical --kind report`; anfs-tu6kr, anfs-iwpr3) is the coordinator's: the `bug-fix` skill (anfs-k3ehi). A fix's suite is its repo's: the kernel's
  AGENTS.md, Testing ("A fix's suite"); the extensions' and anfs/anfs's, the package's own
  `bats packages/<name>/tests </dev/null`. Work the coordinator briefs is merged by
  its agents (`git merge --ff-only`) under the person's standing go; a run's landing (`agm job
  merge <job>`, anfs-591ku) follows this space's `anfsd.approvals` (`merge: person`); push stays
  the person's.
