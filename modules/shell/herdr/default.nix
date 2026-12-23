{
  lib,
  pkgs,
  ...
}: {
  # tmux-flavoured defaults: ctrl+space prefix, `;` for side-by-side splits, and
  # the built-in tokyo-night theme. Everything else (prefix+hjkl pane focus,
  # prefix+[ copy mode with v/y, prefix+1..9 tabs) already matches the tmux
  # config in modules/shell/tmux.nix. Run `herdr config check` after editing.
  programs.herdr = {
    enable = true;
    settings = {
      onboarding = false;
      theme.name = "tokyo-night";
      # Ctrl+Space then o jumps to the agent in the visible toast.
      ui = {
        toast.delivery = "herdr";
        # tmux-style shared dividers: no gaps between splits, no outer frame.
        pane_gaps = false;
        pane_outer_borders = false;
        # Toggle with prefix+b.
        sidebar_start_collapsed = false;
      };
      # Checkouts land in <directory>/<repo>/<branch>. worktree-setup/ is linked
      # once per machine with `herdr plugin link`.
      worktrees.directory = "~/dev/worktrees";
      keys = {
        prefix = "ctrl+space";
        split_vertical = ["prefix+v" "prefix+semicolon"];
        # tmux's default `"` stacked split; shift+quote covers terminals that
        # report `"` as shift+'.
        split_horizontal = ["prefix+minus" "prefix+\"" "prefix+shift+quote"];
        previous_tab = ["prefix+p" "prefix+left" "prefix+ctrl+h"];
        next_tab = ["prefix+n" "prefix+right" "prefix+ctrl+l"];
        last_pane = "prefix+tab";
        # prefix+shift+g (built in) creates a worktree.
        open_worktree = "prefix+shift+o";
        remove_worktree = "prefix+shift+k";
        # Same keys as the tmux sessionizer bindings; scripts/herdr-sessionizer.nix.
        # The tmux session switcher (prefix+C-f) is herdr's built-in prefix+w.
        command = [
          {
            key = "prefix+f";
            type = "popup";
            command = "herdr-sessionizer";
            description = "jump to project workspace";
            width = "80%";
            height = "60%";
          }
          {
            key = "prefix+ctrl+s";
            type = "popup";
            command = "herdr-ssh";
            description = "jump to ssh host workspace";
            width = "80%";
            height = "60%";
          }
          {
            key = "prefix+!";
            type = "shell";
            command = "herdr pane move $HERDR_ACTIVE_PANE_ID --new-tab --focus";
            description = "move pane to new tab";
          }
        ];
      };
    };
  };

  # Wire up the herdr agent-status hook in Claude Code (vendored from
  # `herdr integration install claude`, herdr 0.9.5 / integration v11).
  # Replace our hooks on activation so their store paths follow upgrades.
  home.activation.herdrClaudeHook = lib.hm.dag.entryAfter ["mutableJson"] ''
    settings_path="$HOME/.claude/settings.json"
    if [ -f "$settings_path" ]; then
      tmp_out=$(${pkgs.coreutils}/bin/mktemp)
      ${lib.getExe pkgs.jq} \
        --arg cmd "${lib.getExe pkgs.bash} ${./herdr-claude-hook.sh} session" \
        'def set_hook($event; $name; $entry):
           .hooks[$event] |= (
             (. // []
              | map(.hooks |= map(select((.command // "") | contains($name) | not)))
              | map(select((.hooks // []) | length > 0))) + [$entry]
           );
         set_hook("SessionStart"; "herdr-claude-hook.sh";
           {matcher: "^(startup|resume|clear|compact|fork)$", hooks: [{type: "command", command: $cmd, timeout: 10}]})' \
        "$settings_path" >"$tmp_out"
      ${pkgs.coreutils}/bin/install -m 600 "$tmp_out" "$settings_path"
      rm -f "$tmp_out"
    fi
  '';
}
