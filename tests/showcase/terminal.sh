#!/bin/sh
# What the pictures' terminal shows (tests/showcase/pictures.sh): a made-up folder as a tree.
cd "$HOME" || exit 1
p() { printf '\033[1m~\033[0m \033[2m❯\033[0m %s' "$1"; }
p "eza --tree --icons field-notes"
echo
eza --tree --icons=always --color=always field-notes
echo
p ""
exec sleep infinity
