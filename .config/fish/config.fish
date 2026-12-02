source /usr/share/cachyos-fish-config/cachyos-config.fish

# overwrite greeting
# potentially disabling fastfetch
#function fish_greeting
#    # smth smth
#end

# ── fastfetch greeting ──────────────────────────────────────────────
# The CachyOS config above shows fastfetch as the greeting.
# No fastfetch inside tmux or with NO_FASTFETCH set (the dropdown terminal scratchpad).
if set -q TMUX; or set -q NO_FASTFETCH
    function fish_greeting; end
end
set -e NO_FASTFETCH  # do not pass it on to terminals opened from here

# ── terminal tools: fzf, atuin, bat, zoxide ──
# the variables are for every fish; the tools themselves only load in a terminal,
# so scripts run by fish (fish -c, #!/usr/bin/env fish) start faster
set -gx FZF_DEFAULT_OPTS "--color=16 --layout=reverse --border=none"
set -gx FZF_DEFAULT_COMMAND "fd --type f --hidden --exclude .git"
set -gx FZF_CTRL_T_COMMAND $FZF_DEFAULT_COMMAND
set -gx FZF_CTRL_T_OPTS "--preview 'bat --color=always --style=numbers --line-range :200 {}'"
set -gx FZF_ALT_C_COMMAND "fd --type d --hidden --exclude .git"
set -gx FZF_ALT_C_OPTS "--preview 'eza --tree --level=2 --color=always {}'"
set -gx BAT_THEME ansi
if status is-interactive
    zoxide init fish | source
    # starship prompt (comment out to go back to the CachyOS prompt)
    starship init fish | source
    fzf --fish | source
    atuin init fish --disable-up-arrow | source
end
