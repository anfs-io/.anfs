# The anfs space

`~/spaces/anfs`: the space where anfs itself is worked on, the root space of the organisation anfs.
Its `space.yml` (this directory's, in the anfs source, anfs-io/.anfs) says what is in it.

- **Clones**: `docs` (the space's docs store: `dsm`, the `dsm` and `chorus` skills), `runtime`,
  `events`, `sdk`, `homebrew-tap`, `infra`, `website`. wsm clones them here and never pulls them.
- **Sources, linked in** (`source:` entries, anfs-mtsyn): `core`, `stack` and `anfs` (the sources
  `anfs/core`, `anfs/stack` and `anfs`, this one, `anfs-io/.anfs`) are links to
  `~/.local/share/anfs/sources/anfs/<name>` (core, stack, anfs), the clones the installed tools run
  from (`anfs src ls`). One clone each, two paths: work in either; chorus
  guards both and dsm counts both. Pull with `anfs src update`, push with `anfs src push`. Never
  delete, move or re-clone through a link: `wsm remove` takes the link, never the clone.
- **Searching into the sources**: `rg` and `find` do not follow links. From the space's root, `rg
  -L <pattern>` and `find -L . -name ...` search into `core`, `stack` and `anfs` too; without
  `-L` they see the clones only.
- **Work** happens on a branch, in a job's worktrees (`~/work/<job>`): every governed repo's
  default branch is guarded (the `chorus` skill).
