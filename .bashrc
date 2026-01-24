#!/bin/bash

# If not running interactively, don't do anything
case $- in
    *i*) ;;
      *) return;;
esac

# Path to oh-my-bash installation
export OSH="$HOME/.oh-my-bash"

# oh-my-bash theme
# See https://github.com/ohmybash/oh-my-bash/wiki/Themes
OSH_THEME="powerline-multiline"

# Uncomment the following line to use case-sensitive completion.
# OMB_CASE_SENSITIVE="true"

# Uncomment the following line to use hyphen-insensitive completion.
# OMB_HYPHEN_SENSITIVE="false"

# Uncomment the following line to disable bi-weekly auto-update checks.
# DISABLE_AUTO_UPDATE="true"

# Uncomment the following line to change how often to auto-update (in days).
# export UPDATE_OSH_DAYS=13

# Uncomment the following line to disable colors in ls.
# DISABLE_LS_COLORS="true"

# Uncomment the following line to disable auto-setting terminal title.
# DISABLE_AUTO_TITLE="true"

# Uncomment the following line to enable command auto-correction.
# ENABLE_CORRECTION="true"

# Uncomment the following line to display red dots whilst waiting for completion.
COMPLETION_WAITING_DOTS="true"

# Uncomment the following line if you want to disable marking untracked files
# under VCS as dirty. This makes repository status check for large repositories
# much, much faster.
# DISABLE_UNTRACKED_FILES_DIRTY="true"

# Which completions would you like to load?
completions=(
    git
    ssh
    uv
    nvm
)

# Which aliases would you like to load?
aliases=(
    general
    misc
    ls
    chmod
)

# Which plugins would you like to load?
plugins=(
    git
    nvm
    sudo
)

# Load oh-my-bash
if [[ -f "$OSH/oh-my-bash.sh" ]]; then
    source "$OSH/oh-my-bash.sh"
else
    # Fallback if oh-my-bash is not installed
    PS1='\[\033[01;32m\]\u@\h\[\033[00m\]:\[\033[01;34m\]\w\[\033[00m\]\$ '
fi

# History settings
HISTCONTROL=ignoreboth
HISTSIZE=10000
HISTFILESIZE=20000
shopt -s histappend

# Check window size after each command
shopt -s checkwinsize

# Enable globstar (**)
shopt -s globstar 2>/dev/null

# Load aliases
if [[ -f ~/.bash_aliases ]]; then
    source ~/.bash_aliases
fi

# Environment variables
export PAGER=less
export LESS='-R'

# Add local bin to PATH
if [[ -d "$HOME/.local/bin" ]]; then
    export PATH="$HOME/.local/bin:$PATH"
fi

# NVM support (if installed)
export NVM_DIR="$HOME/.nvm"
[[ -s "$NVM_DIR/nvm.sh" ]] && \. "$NVM_DIR/nvm.sh"
[[ -s "$NVM_DIR/bash_completion" ]] && \. "$NVM_DIR/bash_completion"

# Cargo/Rust support (if installed)
[[ -f "$HOME/.cargo/env" ]] && source "$HOME/.cargo/env"

# Load local customizations if they exist
[[ -f ~/.bashrc.local ]] && source ~/.bashrc.local