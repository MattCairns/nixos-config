{
  inputs,
  lib,
  pkgs,
  ...
}: let
  plugin = name: owner: repo: rev: hash: extra:
    pkgs.vimUtils.buildVimPlugin ({
        inherit name;
        doCheck = false;
        src = pkgs.fetchFromGitHub {inherit owner repo rev hash;};
      }
      // extra);
in {
  programs.nixvim = {
    enable = true;
    # nixvim follows our nixpkgs (flake.nix); say so explicitly to silence its warning.
    nixpkgs.source = inputs.nixpkgs;
    viAlias = true;
    vimAlias = true;

    clipboard = {
      providers = {
        wl-copy.enable = true; # For Wayland
        xsel.enable = true; # For X11
      };
      register = "unnamedplus";
    };

    diagnostic.settings.virtual_text = true;

    opts = {
      number = true;
      relativenumber = true;
      autoread = true;
      showmode = false;
      breakindent = true;
      undofile = true;
      ignorecase = true;
      smartcase = true;
      updatetime = 250;
      timeoutlen = 500;
      splitright = true;
      splitbelow = true;
      inccommand = "split";
      cursorline = true;
      scrolloff = 10;
      hlsearch = true;
    };

    globals = {
      mapleader = "\\";
      maplocalleader = "\\";
      ttimeoutlen = 100;
      have_nerd_font = false;
    };

    keymaps = lib.mapAttrsToList (key: action: {inherit key action;}) {
      "<leader>qn" = "<cmd>:cn<CR>";
      "<leader>qp" = "<cmd>:pn<CR>";
      "<leader>oo" = "<cmd>Oil<CR>";
      "<leader>lg" = "<cmd>LazyGit<CR>";
      "<leader>fm" = "<cmd>lua require('conform').format({async = true})<CR>";
      "<leader>pp" = "<cmd>Presenting<CR>";
      "<leader>cr" = "<cmd>CodeReview<CR>";
      "<leader>dv" = "<cmd>DiffviewOpen<CR>";
      "<leader>dc" = "<cmd>DiffviewClose<CR>";
    };

    colorschemes.tokyonight.enable = true;

    extraPlugins = [
      (plugin "telescope-cargo-workspace-nvim" "MattCairns" "telescope-cargo-workspace.nvim" "919662e90521ef477f4c1e46297a760e884a5127" "sha256-XdGJrPgEw9Sbfjf4spRVWaLbb6i3omJX//QrRkti9yg=" {})
      (plugin "99-nvim" "ThePrimeagen" "99" "ec9872f7df7f4eb8b319719c1c253eb3ea8877ed" "sha256-z8hafm8EWS7dXoDXnZ/1ddvtpWKVUtJfvQmWT4zXIdg=" {})
      (plugin "presenting-nvim" "sotte" "presenting.nvim" "aa32b58b86fb1467922396f058cd69b1dc85b6e6" "sha256-nAOKUW01KyC5kCP86s0KUsNPfb9wWngDNH3KWvKBwo8=" {})
      # Amber (.ab) filetype detection + syntax highlighting
      (plugin "amber-vim" "amber-lang" "amber-vim" "0cd0acda4e3d168ac7a3d1a8fa6a361e37bbb6bc" "sha256-eQV2YUs7brdSC1g4tsm4pRlXQaqZl8d4BJEi3xBR3kI=" {})
      (plugin "codereview-nvim" "afewyards" "codereview.nvim" "3b7a2bdc92614f88d85c0813bf65bc84b76c0c30" "sha256-ItZyEZ/BLCshhHP24jDlO1w/3l4orvkfPUkkxfzeMtQ=" {
        dependencies = [pkgs.vimPlugins.plenary-nvim];
      })
    ];

    extraConfigLua = ''
      -- Configure 99 plugin
      local _99 = require("99")
      _99.setup({
        provider = _99.Providers.ClaudeCodeProvider,  -- Use _99.Providers.OpenCodeProvider for OpenAI
        tmp_dir = "/tmp/" .. vim.fs.basename(vim.uv.cwd()) .. ".99",
      })

      -- Keybindings for 99 plugin
      vim.keymap.set("v", "<leader>nv", function() _99.visual() end, { desc = "99: Visual selection" })
      vim.keymap.set("v", "<leader>nt", function()
        _99.visual({
          additional_prompt = "Add tracing/logging to this selected code. Keep changes minimal and preserve behavior. If this is Rust, use tracing. Otherwise, use the project's existing logging conventions if present; if not, add a minimal idiomatic logging approach for the language.",
        })
      end, { desc = "99: Add tracing logs" })
      vim.keymap.set("n", "<leader>ns", function() _99.search() end, { desc = "99: Search project" })
      vim.keymap.set("n", "<leader>nx", function() _99.stop_all_requests() end, { desc = "99: Stop all requests" })
      vim.keymap.set("n", "<leader>nl", function() _99.view_logs() end, { desc = "99: View logs" })

      require("presenting").setup({})

      require("codereview").setup({})
    '';

    plugins = {
      treesitter = {
        enable = true;
        settings = {
          highlight = {
            enable = true;
            additional_vim_regex_highlighting = true;
          };
          indent.enable = true;
        };
      };

      lsp = {
        enable = true;
        keymaps = {
          lspBuf = {
            "<leader>ca" = "code_action";
            "<leader>rn" = "rename";
            "K" = "hover";
            "gD" = "declaration";
            "gd" = "definition";
          };
          diagnostic = {
            "<leader>dn" = "goto_prev";
            "<leader>dp" = "goto_next";
            "<leader>e" = "open_float";
            "<leader>q" = "setloclist";
          };
        };
        servers = {
          nil_ls.enable = true;
          cmake.enable = true;
          clangd.enable = true;
          buf_ls.enable = true;
          dockerls.enable = true;
          pyrefly.enable = true;
          bashls.enable = true;
          jsonls.enable = true;
        };
      };

      cmp = {
        enable = true;
        autoEnableSources = true;
        settings = {
          completion.completeopt = "menu,menuone,noinsert";
          sources = [
            {name = "nvim_lsp";}
            {name = "path";}
            {name = "buffer";}
          ];
          mapping = {
            "<C-n>" = "cmp.mapping.select_next_item()";
            "<C-p>" = "cmp.mapping.select_prev_item()";
            "<C-b>" = "cmp.mapping.scroll_docs(-4)";
            "<C-f>" = "cmp.mapping.scroll_docs(4)";
            "<C-y>" = "cmp.mapping.confirm { select = true }";
            "<C-Space>" = "cmp.mapping.complete {}";
          };
        };
      };

      comment.enable = true;
      conform-nvim = {
        enable = true;
        autoLoad = true;
        settings = {
          formatters_by_ft.python = ["black"];
          notify_on_error = true;
          notify_no_formatters = true;
          format_on_save = ''
            function(bufnr)
              local disable_filetypes = { c = true, cpp = true }
              return {
                timeout_ms = 500,
                lsp_fallback = not disable_filetypes[vim.bo[bufnr].filetype]
              }
            end
          '';
        };
      };
      fidget.enable = true;
      gitsigns.enable = true;
      lazygit.enable = true;
      lualine.enable = true;
      neotest = {
        enable = true;
        adapters.rust.enable = true;
      };
      noice.enable = true;
      nvim-autopairs.enable = true;
      oil.enable = true;
      repeat.enable = true;
      sleuth.enable = true;
      trouble.enable = true;
      vim-surround.enable = true;
      web-devicons.enable = true;
      fugitive.enable = true;
      diffview.enable = true;
      codecompanion = {
        enable = true;
        settings = {
          strategies = lib.genAttrs ["agent" "chat" "inline"] (_: {adapter = "openai";});
          adapters.openai.__raw = ''
             function()
              return require("codecompanion.adapters").extend("openai", {
                env = {
                  api_key = os.getenv("OPENAI_API_KEY"),
                },
              })
            end
          '';
        };
      };

      rustaceanvim = {
        enable = true;
        settings = {
          server = {
            # Hold diagnostics until rust-analyzer is quiescent (proc macros and
            # build scripts loaded) on startup, so unexpanded-macro cascade errors
            # never show. Buffered diagnostics are flushed once ready.
            handlers.__raw = ''
              (function()
                local ready, pending = {}, {}
                local publish = vim.lsp.diagnostic.on_publish_diagnostics
                return {
                  ['experimental/serverStatus'] = function(err, result, ctx, cfg)
                    local id = ctx.client_id
                    if result and result.quiescent and not ready[id] then
                      ready[id] = true
                      for _, p in pairs(pending[id] or {}) do
                        publish(p[1], p[2], p[3], p[4])
                      end
                      pending[id] = nil
                    end
                    return require('rustaceanvim.server_status').handler(err, result, ctx, cfg)
                  end,
                  ['textDocument/publishDiagnostics'] = function(err, result, ctx, cfg)
                    local id = ctx.client_id
                    if ready[id] then
                      return publish(err, result, ctx, cfg)
                    end
                    pending[id] = pending[id] or {}
                    pending[id][result.uri] = { err, result, ctx, cfg }
                  end,
                }
              end)()
            '';
            default_settings = {
              rust-analyzer = {
                check = {
                  command = "clippy";
                  workspace = false;
                  extraArgs = ["--no-deps"];
                };
                cargo = {
                  allFeatures = false;
                  allTargets = false;
                  runBuildScripts = true;
                  targetDir = true;
                };
                procMacro.enable = true;
                diagnostics.disabled = ["unresolved-proc-macro"];
                cachePriming = {
                  enable = true;
                  numThreads = 2;
                };
                lru.capacity = 256;
                inlayHints.lifetimeElisionHints.enable = "always";
              };
            };
            standalone = false;
          };
        };
      };

      telescope = {
        enable = true;
        keymaps = {
          "<leader>fg" = "live_grep";
          "<leader>ff" = "find_files";
          "<leader>fb" = "buffers";
          "<leader>fs" = "grep_string";
          "<leader>fd" = "diagnostics";
          "<leader>fi" = "lap_implementations";
          "<leader>fw" = "telescope-cargo-workspace switch";
        };
      };
    };
  };
}
