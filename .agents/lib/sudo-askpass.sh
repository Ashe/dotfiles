#!/usr/bin/env bash
# sudo runs this as its askpass helper, so it prints the password file and nothing else
exec cat -- "${DOTFILES_SUDO_FILE:?}"
