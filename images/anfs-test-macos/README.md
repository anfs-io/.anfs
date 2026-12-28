# anfs-test-macos

The macOS test box's image (the machine `machines/anfs-test-macos`, `tests/roundtrip-macos`), on the tart
backend: Apple silicon only. It starts from Cirrus Labs' vanilla macOS (`base:`, a 25 GB pull the
first time), not an ISO, so it has no answer file. It is plain: no steps. What makes it the test
box is the machine's `user_data` (pmm applies it over ssh at the machine's first up: macOS has no
cloud-init; `pmm help user-data`).

| File | What it is |
| --- | --- |
| `image.yml` | the base image, 4 cpus and 8 GB for the build, the user and the stock image's account |
| `test.sh` | what `pmm image test anfs-test-macos` checks: vanilla, the key in the stock account |

## What a machine gets

- **`admin`/`admin`**, the stock image's account (`user.bootstrap`): pmm uses it once, with its
  password, to install the image's key, and runs a machine's `user_data` as root through its
  sudo. It is pmm's login until a machine's `user_data` makes its own.
- **No Homebrew and no Xcode command line tools**, on purpose: a run exercises all of
  `install.sh`.

The machine `machines/anfs-test-macos` adds, in its `user_data`: **`owner`**, an admin whose
password is `owner` (the sudo prompt is part of what is tested), pmm's login (`pmm shell`), with
the image's key; **`other`**, who is not an admin (password `other`, no key); sudo's relaxed
timestamp (`/etc/sudoers.d/ppm-vm`); `/etc/gitconfig`; and **`/src`**, a link
(`/etc/synthetic.conf`, realized by `apfs.util -t`) to where tart mounts volumes, the host's
sources read-only (`volumes: ["${ANFS_DATA_SOURCES_HOME}/*:/src:ro"]`, each organisation at
`/src/<org>`: `/src/anfs/kernel`).

## A screen

`gui: window` in a machine's settings (or `pmm up --gui`) opens tart's window on the host; `gui:
vnc` (`--vnc`) is `tart run --vnc`: the guest's screen over Screen Sharing at `vnc://<address>`
(tart asks for Remote Login in the guest, which pmm's ssh needs anyway). Not built here, a later
option: Screen Sharing set up by the machine's `user_data` for the `owner` account, so a screen survives
a guest reboot without the host's tart window.

It matches the Linux test boxes (`containers/anfs-test-*`), so the same tests mean the same thing
on both. Apple allows two macOS guests running at once.
