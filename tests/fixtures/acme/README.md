# acme — fixture org source for anfs tests

A stand-in for a real org repo (lgat): one source holding every kind, so a single
`anfs organization create acme` + `anfs source install acme` exercises every tool.

| Dir | Tool | What |
| --- | --- | --- |
| `packages/hello` | ppm | a script stowed to `~/.local/bin/acme-hello`, no dependencies |
| `packages/acme-infra` | ppm | depends on `fnox`, which lives in another source (anfs/extensions) |
| `containers/whoami` | pcm | a tiny HTTP service, following pcm's conventions |
| `containers/inspector` | pcm | an idle box with every source mounted (the `anfs-sources` mount set) |
| `images/hello` | pmm | an image built on anfs's `debian-13` (`from:`) |
| `machines/hello` | pmm | a machine from that image |
| `skills/acme-hello` | psm | one skill |
| `spaces/main/org`, `spaces/main/tech` | wsm | two spaces (`main/` is a directory), `acme/main/org` with a repository |

Nothing here needs credentials: the space repo is a public https URL.
