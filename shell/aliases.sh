# shellcheck shell=sh
# Shared aliases for Bash and Zsh

# Colorized grep
alias grep='grep --color=auto'
alias fgrep='fgrep --color=auto'
alias egrep='egrep --color=auto'

# Safer directory creation
alias mkdir='mkdir -pv'

# Modern ls (eza) with standard ls fallback
if command -v eza >/dev/null 2>&1; then
    alias ls='eza --group-directories-first'
    alias ll='eza -la --git --group-directories-first'
    alias la='eza -a --group-directories-first'
    alias lt='eza --tree --level=2'
else
    alias ls='ls --color=auto'
    alias ll='ls -alF'
    alias la='ls -A'
fi

# Paging with bat when available
if command -v bat >/dev/null 2>&1; then
    alias catp='bat --paging=always'
fi

# Tmux shortcut
if command -v tmux >/dev/null 2>&1; then
    alias tl='tmux ls'
fi

# Git shortcuts
alias g='git'
alias gs='git status'
alias ga='git add'
alias gc='git commit'
alias gp='git push'
alias gpl='git pull'
alias gco='git checkout'
alias gsw='git switch'
alias gb='git branch'
alias gd='git diff'
alias gl='git log --oneline -20'
alias glog='git log --graph --oneline --decorate --all'

# Docker shortcuts (loaded only when docker is installed)
if command -v docker >/dev/null 2>&1; then
    alias d='docker'
    alias dc='docker compose'
    alias dps='docker ps'
    alias dpsa='docker ps -a'
    alias dimg='docker images'
    alias dlog='docker logs -f'
    alias dexec='docker exec -it'
    alias dprune='docker system prune -f'
fi

# Kubernetes shortcuts (loaded only when kubectl is installed)
if command -v kubectl >/dev/null 2>&1; then
    alias k='kubectl'
    alias kgp='kubectl get pods'
    alias kgs='kubectl get svc'
    alias kgn='kubectl get nodes'
    alias kdp='kubectl describe pod'
    alias kl='kubectl logs -f'
    alias kexec='kubectl exec -it'
    alias kctx='kubectl config current-context'
    alias kns='kubectl config set-context --current --namespace'
fi

# Utilities
alias h='history'
alias j='jobs -l'
alias path='printf "%s\n" "$PATH" | tr ":" "\n"'
alias now='date +"%Y-%m-%d %H:%M:%S"'
alias week='date +%V'
alias serve='python3 -m http.server 8000'
alias myip='curl -fsSL https://ifconfig.me'

# Shell-aware reload
if [ -n "${ZSH_VERSION:-}" ]; then
    alias reload='. ~/.zshrc'
else
    alias reload='. ~/.bashrc'
fi
