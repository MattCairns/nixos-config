{
  pkgs,
  config,
  lib,
  ...
}: let
  secretEnv = {
    OPENAI_API_KEY = "openai-api-key";
    TOGGL_API_KEY = "toggl-api-key";
    GITLAB_TOKEN = "gitlab-token";
    BW_SESSION = "bitwarden-session-key";
    VAULT_PASS = "vessel-configs-vault-pass";
    MENDER_API_KEY = "mender-api-key";
    MENDER_TENANT_TOKEN = "mender-tenant-token";
    XMG_USER_STAGING = "xmg-user-staging";
    XMG_PASS_STAGING = "xmg-pass-staging";
    XMG_ENTRY_USER_STAGING = "xmg-entry-user-staging";
    XMG_ENTRY_PASS_STAGING = "xmg-entry-pass-staging";
  };
  fd = "${pkgs.fd}/bin/fd --hidden --follow --exclude .git";
in {
  sops.secrets = lib.genAttrs (lib.attrValues secretEnv) (_: {});

  programs = {
    starship.enable = true;
    atuin.enable = true;
    nix-index.enable = true;
    zoxide.enable = true;
    cargo-warp = {
      enable = true;
      settings = {
        defaults.release = true;
        hosts = {
          "dx*".target = "aarch64-unknown-linux-musl";
          "dxlo" = {};
        };
      };
    };
    direnv = {
      enable = true;
      nix-direnv.enable = true;
      silent = true;
    };

    fzf = {
      enable = true;
      defaultCommand = "${fd} --type f";
      fileWidget.command = "${fd} --type f";
      changeDirWidget.command = "${fd} --type d";
      # Atuin owns Ctrl-R.
      historyWidget.command = "";
    };

    fish = {
      enable = true;
      generateCompletions = true;
      interactiveShellInit =
        # fish
        ''
          function fish_greeting
          end
          set -gx ANSIBLE_VAULT_PASSWORD_FILE ${config.sops.secrets.vessel-configs-vault-pass.path}
        ''
        + lib.concatStrings (lib.mapAttrsToList (var: secret: ''
            set -gx ${var} (cat ${config.sops.secrets.${secret}.path})
          '')
          secretEnv);
      plugins = [
        {
          name = "sponge";
          inherit (pkgs.fishPlugins.sponge) src;
        }
      ];
      shellAliases = {
        ls = "eza";
        nd = "nix develop";
        mkenv = "echo 'use flake' >> .envrc";
        du = "dust";
        grep = "rg";
      };
    };
  };
}
