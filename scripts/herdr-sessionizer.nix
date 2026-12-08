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
          selected=$(${pkgs.findutils}/bin/find ~/dev/oor ~/dev/personal ~/dev/scratch -mindepth 1 -maxdepth 1 -type d | ${pkgs.fzf}/bin/fzf)
        fi
        [[ -z $selected ]] && exit 0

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
