{ ... }:

# tmux держит сессию на машине: связь с телефоном оборвалась — работа продолжается.
# Вход с клиента: `mosh badrabbitpc -- tmux new -A -s main`.
{
  programs.tmux = {
    enable = true;
    mouse = true;
    terminal = "tmux-256color";
    historyLimit = 50000;
    escapeTime = 0; # иначе Esc в neovim запаздывает
    baseIndex = 1;
    extraConfig = ''
      set -ga terminal-overrides ",*:Tc"
      set -g status-style "bg=#0c0c0c,fg=#ac7e7c"
      set -g status-left "#[fg=#d33637,bold] #S "
      set -g status-right "#[fg=#611a1c]#H "
      set -g window-status-current-style "fg=#d33637,bold"
      set -g pane-border-style "fg=#351212"
      set -g pane-active-border-style "fg=#d33637"
    '';
  };
}
