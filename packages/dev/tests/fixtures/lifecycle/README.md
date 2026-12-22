# lcuser — the lifecycle loops' user source

A stand-in for a person's own source (rws, rjayroach), in its two shapes. `lifecycle` builds it
into one git repo, served in the guest at `/var/tmp/anfs-lifecycle/lcuser.git` and listed by its `file://` URL (cloned, not linked): `old/` is the
first commit (tag `old`), `new/` the second (tag `new`, and `main`).

| | `old/` (as rws was on 2026-12-11) | `new/` (as rws is) |
| --- | --- | --- |
| `organization.yml` | none | `name: lcuser`, its default source (the `file://` URL) |
| `packages/anfs` | `user.list`, `anfs.conf` | `anfs.env` (a layer of anfs/anfs's) |
| `stacks/lc-base` | `stack/op` | `anfs/1password`, the skill `lcuser/lc-hello` |
| `packages/hello` | `lc-hello` | the same |

`old/` lists itself under the alias `user`, and its stack names `user/anfs` and `user/hello`: old
core's install.sh registers `--repo` as `user` (`PPM_USER_REPO_ALIAS`) and installs `user/anfs`,
so a list naming it otherwise renamed the source and a rerun found no `user/anfs`.

The upgrade loop installs `old` on old core and stack, then moves `main` to `new`, as a push
would. Nothing here needs credentials. See `../../LIFECYCLE.md`.
