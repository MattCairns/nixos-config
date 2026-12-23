# herdr equivalents of tmux-sessionizer / tmux-switch-ssh-session: pick a
# project dir or SSH host with fzf, then focus the herdr workspace with that
# label, creating it first if needed.
{pkgs}: let
  # $1 = workspace label; prints the workspace_id or nothing.
  findWorkspace = ''
    find_workspace() {
      herdr workspace list \
        | ${pkgs.jq}/bin/jq -r --arg l "$1" \
          'first(.result.workspaces[] | select(.label == $l) | .workspace_id) // empty'
    }
  '';
in
  pkgs.symlinkJoin {
    name = "herdr-sessionizer";
    paths = [
      (pkgs.writeShellScriptBin "herdr-sessionizer" ''
        ${findWorkspace}
        if [[ $# -eq 1 ]]; then
          selected=$1
        else
          selected=$({
            ${pkgs.findutils}/bin/find ~/dev/oor ~/dev/personal ~/dev/scratch -mindepth 1 -maxdepth 1 -type d
            ${pkgs.findutils}/bin/find ~/dev/worktrees -mindepth 2 -maxdepth 2 -type d 2>/dev/null
          } | ${pkgs.fzf}/bin/fzf)
        fi
        [[ -z $selected ]] && exit 0

        # Linked worktrees open through herdr so they group under their repo.
        gitdir=$(git -C "$selected" rev-parse --path-format=absolute --git-dir 2>/dev/null)
        common=$(git -C "$selected" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)
        if [[ -e $selected/.git && $gitdir != "$common" && $common == */.git ]]; then
          main=$(dirname "$common")
          name=$(basename "$main" | tr . _)
          if [[ -z $(find_workspace "$name") ]]; then
            herdr workspace create --cwd "$main" --label "$name" --no-focus >/dev/null
          fi
          herdr worktree open --cwd "$main" --path "$selected" --focus >/dev/null
          exit
        fi

        name=$(basename "$selected" | tr . _)
        id=$(find_workspace "$name")
        if [[ -n $id ]]; then
          herdr workspace focus "$id" >/dev/null
        else
          herdr workspace create --cwd "$selected" --label "$name" --focus >/dev/null
        fi
      '')
      (pkgs.writeShellScriptBin "herdr-ssh" ''
        ${findWorkspace}
        if [[ $# -eq 1 ]]; then
          selected=$1
        else
          selected=$(${pkgs.gawk}/bin/awk '/^Host / {print $2}' ~/.ssh/config | ${pkgs.fzf}/bin/fzf)
        fi
        [[ -z $selected ]] && exit 0

        name="ssh-$(echo "$selected" | tr . _)"
        id=$(find_workspace "$name")
        if [[ -n $id ]]; then
          herdr workspace focus "$id" >/dev/null
        else
          pane=$(herdr workspace create --label "$name" --focus | ${pkgs.jq}/bin/jq -r '.result.root_pane.pane_id')
          herdr pane run "$pane" "ssh $selected" >/dev/null
        fi
      '')
    ];
  }
