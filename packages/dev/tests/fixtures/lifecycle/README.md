# lcuser — the lifecycle loops' user source

A stand-in for a person's own source (rws, rjayroach). `lifecycle` builds it into a git repo, one
commit on `main`, served in the guest at `/var/tmp/anfs-lifecycle/lcuser.git` and listed by its
`file://` URL (cloned, not linked).

| | |
| --- | --- |
| `organization.yml` | `name: lcuser`, its default source (the `file://` URL) |
| `packages/anfs` | `anfs.env` (a layer of anfs/anfs's) |
| `stacks/lc-base` | `anfs/1password`, the skill `lcuser/lc-hello` |
| `packages/hello` | `lc-hello` |

Nothing here needs credentials. See `../../LIFECYCLE.md`.
