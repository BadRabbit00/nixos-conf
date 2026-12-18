_:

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

      # Alt-раскладка под niri (Super до телефона не доходит): окно tmux = workspace,
      # панель = окно niri. Без префикса.

      # niri: focus-workspace N (окно N создаётся, если его нет)
      bind -n M-1 if -F "#{W:#{?#{==:#{window_index},1},1,}}" "select-window -t :1" "new-window -t :1 -c '#{pane_current_path}'"
      bind -n M-2 if -F "#{W:#{?#{==:#{window_index},2},1,}}" "select-window -t :2" "new-window -t :2 -c '#{pane_current_path}'"
      bind -n M-3 if -F "#{W:#{?#{==:#{window_index},3},1,}}" "select-window -t :3" "new-window -t :3 -c '#{pane_current_path}'"
      bind -n M-4 if -F "#{W:#{?#{==:#{window_index},4},1,}}" "select-window -t :4" "new-window -t :4 -c '#{pane_current_path}'"
      bind -n M-5 if -F "#{W:#{?#{==:#{window_index},5},1,}}" "select-window -t :5" "new-window -t :5 -c '#{pane_current_path}'"
      bind -n M-6 if -F "#{W:#{?#{==:#{window_index},6},1,}}" "select-window -t :6" "new-window -t :6 -c '#{pane_current_path}'"
      bind -n M-7 if -F "#{W:#{?#{==:#{window_index},7},1,}}" "select-window -t :7" "new-window -t :7 -c '#{pane_current_path}'"
      bind -n M-8 if -F "#{W:#{?#{==:#{window_index},8},1,}}" "select-window -t :8" "new-window -t :8 -c '#{pane_current_path}'"
      bind -n M-9 if -F "#{W:#{?#{==:#{window_index},9},1,}}" "select-window -t :9" "new-window -t :9 -c '#{pane_current_path}'"

      # niri: move-column-to-workspace N (Alt+Shift+цифра; нет окна N - создаётся из панели)
      bind -n 'M-!' if -F "#{W:#{?#{==:#{window_index},1},1,}}" "join-pane -t :1" "if -F '#{==:#{window_panes},1}' 'move-window -t :1' 'break-pane -t :1'"
      bind -n 'M-@' if -F "#{W:#{?#{==:#{window_index},2},1,}}" "join-pane -t :2" "if -F '#{==:#{window_panes},1}' 'move-window -t :2' 'break-pane -t :2'"
      bind -n 'M-#' if -F "#{W:#{?#{==:#{window_index},3},1,}}" "join-pane -t :3" "if -F '#{==:#{window_panes},1}' 'move-window -t :3' 'break-pane -t :3'"
      bind -n 'M-$' if -F "#{W:#{?#{==:#{window_index},4},1,}}" "join-pane -t :4" "if -F '#{==:#{window_panes},1}' 'move-window -t :4' 'break-pane -t :4'"
      bind -n 'M-%' if -F "#{W:#{?#{==:#{window_index},5},1,}}" "join-pane -t :5" "if -F '#{==:#{window_panes},1}' 'move-window -t :5' 'break-pane -t :5'"
      bind -n 'M-^' if -F "#{W:#{?#{==:#{window_index},6},1,}}" "join-pane -t :6" "if -F '#{==:#{window_panes},1}' 'move-window -t :6' 'break-pane -t :6'"
      bind -n 'M-&' if -F "#{W:#{?#{==:#{window_index},7},1,}}" "join-pane -t :7" "if -F '#{==:#{window_panes},1}' 'move-window -t :7' 'break-pane -t :7'"
      bind -n 'M-*' if -F "#{W:#{?#{==:#{window_index},8},1,}}" "join-pane -t :8" "if -F '#{==:#{window_panes},1}' 'move-window -t :8' 'break-pane -t :8'"
      bind -n 'M-(' if -F "#{W:#{?#{==:#{window_index},9},1,}}" "join-pane -t :9" "if -F '#{==:#{window_panes},1}' 'move-window -t :9' 'break-pane -t :9'"

      # niri: focus-column-left/right, focus-window-up/down
      bind -n M-Left select-pane -L
      bind -n M-Right select-pane -R
      bind -n M-Up select-pane -U
      bind -n M-Down select-pane -D

      # niri: move-column-left/right, move-window-up/down (фокус остаётся на панели)
      bind -n M-S-Left swap-pane -t '{left-of}' \; select-pane -t '{left-of}'
      bind -n M-S-Right swap-pane -t '{right-of}' \; select-pane -t '{right-of}'
      bind -n M-S-Up swap-pane -t '{up-of}' \; select-pane -t '{up-of}'
      bind -n M-S-Down swap-pane -t '{down-of}' \; select-pane -t '{down-of}'

      # niri: Ctrl+Alt+стрелки меняют ширину/высоту
      bind -n C-M-Left resize-pane -L 5
      bind -n C-M-Right resize-pane -R 5
      bind -n C-M-Up resize-pane -U 3
      bind -n C-M-Down resize-pane -D 3

      # niri: Mod+Return (новая колонка), Mod+Q (close-window), Mod+F (maximize-column)
      bind -n M-Enter split-window -h -c "#{pane_current_path}"
      bind -n M-q kill-pane
      bind -n M-f resize-pane -Z

      # niri: Mod+H (hotkey overlay)
      bind -n M-h list-keys -T root

      # Те же буквы на русской раскладке (й, а, р)
      bind -n M-й kill-pane
      bind -n M-а resize-pane -Z
      bind -n M-р list-keys -T root
    '';
  };
}
