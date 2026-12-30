#!/bin/sh
# What the pictures' terminals show (tests/showcase/pictures.sh): a made-up folder as a tree, in the
# second one the script in it.
cd "$HOME/field-notes" || exit 1
p() { printf '\033[1mfield-notes\033[0m \033[2m❯\033[0m %s' "$1"; }
title() { printf '\033]2;%s\007' "$1"; }
if [ -e "$HOME/.second-terminal" ]; then
	title build.py
	p "bat build.py"
	echo
	bat --plain --paging=never --color=always --theme=ansi build.py
else
	touch "$HOME/.second-terminal"
	title field-notes
	p "eza --tree --icons"
	echo
	eza --tree --icons=always --color=always
fi
echo
p ""
exec sleep infinity
