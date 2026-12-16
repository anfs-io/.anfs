# lcuser — the lifecycle loops' user source

A stand-in for a person's own source (rws, rjayroach), in its two shapes. `lifecycle` builds it
into one git repo, served in the guest at `/var/tmp/anfs-lifecycle/lcuser.git` and listed by its `file://` URL (cloned, not linked): `old/` is the
first commit (tag `old`), `new/` the second (tag `new`, and `main`).

| | `old/` (as rws was on 2026-12-11) | `new/` (as rws is) |
| --- | --- | --- |
| `packages/anfs` | `user.list`, `anfs.conf` | `user.yml`, `anfs.env` (a layer of core/anfs's) |
| `stacks/lc-base` | `stack/op` | `stack/1password`, the skill `lcuser/lc-hello` |
| `packages/hello` | `lc-hello` | the same |

The upgrade loop installs `old` on old core and stack, then moves `main` to `new`, as a push
would. Nothing here needs credentials. See `../../LIFECYCLE.md`.
