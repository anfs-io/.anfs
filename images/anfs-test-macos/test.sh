#!/bin/bash
# The macOS test box's image: vanilla (the test users and /src are the machine's user_data)
set -euo pipefail
grep -q ssh-ed25519 /Users/admin/.ssh/authorized_keys && echo "ok  the stock account accepts the image's key"
! id owner >/dev/null 2>&1 && [ ! -e /src ] && echo "ok  no test users, no /src (the machine's user_data)"
! command -v brew >/dev/null && ! xcode-select -p >/dev/null 2>&1 && echo "ok  no Homebrew, no Xcode CLT (vanilla)"
