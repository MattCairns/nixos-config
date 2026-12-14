# AGENTS.md

Guide for coding agents working in this NixOS + Home Manager flake.

## Hosts
Defined in `machines/default.nix`:
- `framework`: Framework 13 AMD laptop (daily driver).
- `desktop`: NVIDIA desktop, installed with `nix run .#install-desktop` (disko). Slow to build (CUDA); evaluate instead of building unless asked:
  `nix eval --raw .#nixosConfigurations.desktop.config.system.build.toplevel.drvPath`

## Layout
- `flake.nix`: inputs, packages (`install-desktop`, `hypruse`), formatter.
- `machines/default.nix`: `mkHost`. Every host gets `config/core.nix` (boot, locale, nix, user, opt-in persistence); `framework` and `desktop` also get `config/workstation.nix` (desktop stack, disko, sops, Home Manager). `laptop` is a headless router with core only. `user` and `inputs` are passed as specialArgs to both NixOS and HM modules.
- `machines/<host>/configuration.nix`: host-only settings. `machines/desktop/install.nix`: the disko installer.
- `config/home.nix`: shared HM settings and package list; imports `modules/`.
- `config/disko.nix`: reusable disk layout (EFI + swap + LUKS → btrfs subvolumes).
- `config/optin-persistence.nix`: impermanence; `/` is rolled back to `root-blank` on boot, so state that must survive goes under `/persist`.
- `modules/`: HM modules, listed in `modules/default.nix`:
  - `shell/`: fish and CLI tools, git, tmux, herdr, nixvim, ghostty.
  - `ai/`: Claude Code (+ the `claude-home` profile), Codex, opencode, pi, skills. `ai/mcp.nix` wires every MCP server to the agents that use it.
  - `desktop/`: Hyprland, Noctalia, Firefox (+ work-profile wrappers for Slack/glab), hyprwhspr, Orca.
  - `lib.nix`: `my.mutableJson.<path>`, deep-merged into JSON files that apps also write.
- Custom options: `my.mutableJson`, `my.codexMcp` (`ai/codex.nix`), `my.claudeHome.mcpServers` (`ai/claude-code.nix`). Use them instead of hand-written activation scripts.
- `scripts/*.nix`: `{pkgs}: writeShellScriptBin ...` scripts; every file there is added to `home.packages` automatically. `scripts/bin/` is linked to `~/.config/bin`.

## Secrets
sops-nix, HM level only. Secrets live in `secrets/secrets.yaml`, decrypted with `~/.ssh/id_ed25519`, and are declared in `sops.secrets` in the module that uses them. Never commit plaintext secrets or decrypted output.

## Commands
- Format: `alejandra .`
- Lint (CI): `alejandra --check .`, `nix run nixpkgs#deadnix -- .`, `nix run nixpkgs#statix -- check .`
- Check: `nix flake check --show-trace`
- Build: `nix build .#nixosConfigurations.framework.config.system.build.toplevel`
- Apply: `nh os test` / `nh os switch` (or `nixos-rebuild test|switch --flake .#framework`; runs without a sudo password). Use `test` first for boot/kernel/display/network/auth changes.
- Update inputs: `nix flake update nixpkgs` for package bumps; `nix flake update` (all inputs) only when needed, since it changes far more

## Style
- `alejandra` formatting is the source of truth.
- Remove unused arguments (deadnix runs in CI).
- Use `user` / `config.home.homeDirectory` / `config.xdg.configHome` rather than hardcoding `matthew` or `/home/matthew`.
- Use `let ... in` for values reused more than once, and prefer `inherit`.
- Single-file modules are `<name>.nix`; use `<name>/default.nix` only when the module has companion files. Add new modules to `modules/default.nix`.
