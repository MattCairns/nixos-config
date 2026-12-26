# MCP servers and which agents get them: Claude Code (work `claude`), the
# claude-home profile (also gets home-based servers), opencode, Codex, pi,
# Claude Desktop and agy. Blender's server lives in ./blender.nix.
{
  config,
  lib,
  osConfig,
  pkgs,
  ...
}: let
  inherit (config.sops) secrets;
  npx = "${pkgs.nodejs}/bin/npx";
  # Tailscale Serve on the Unraid box (shared from its tailnet); Let's Encrypt cert.
  nas = "https://nas.alligator-beaver.ts.net";
  executor = "${nas}/mcp";
  devtools = "${executor}?connection=fc40e3c7-2e1c-412d-bd3b-9e1833b741c5";
  # rag-mcp on nas: hybrid search over Docling-processed docs (/mnt/user/rag),
  # behind Tailscale Serve at /rag. Source: /mnt/cache_nvme/appdata/rag/src on nas.
  rag = "${nas}/rag/mcp";
  atlassian = "https://mcp.atlassian.com/v2/mcp";
  nixos = ["nix" "run" "github:utensils/mcp-nixos"];
  playwright = lib.getExe pkgs.playwright-mcp;
  hypruse = pkgs.callPackage ./hypruse.nix {};
  # Codex rejects the executor's OAuth issuer metadata; mcp-remote signs in over stdio.
  mcpRemote = url: [npx "-y" "mcp-remote@0.16.0" url];

  homeAssistant = pkgs.writeShellScript "home-assistant-mcp" ''
    exec ${npx} -y mcp-remote@0.16.0 "$(cat ${secrets.ha-mcp-url.path})" --allow-http
  '';
  # Read each secret file directly so passwords with shell metacharacters survive.
  actualBudget = pkgs.writeShellScript "actual-mcp" ''
    export ACTUAL_SERVER_URL="$(cat ${secrets.actual-server-url.path})"
    export ACTUAL_PASSWORD="$(cat ${secrets.actual-password.path})"
    export ACTUAL_BUDGET_SYNC_ID="$(cat ${secrets.actual-budget-sync-id.path})"
    export ACTUAL_DATA_DIR="${config.xdg.cacheHome}/actual-mcp"
    mkdir -p "$ACTUAL_DATA_DIR"
    # It logs uncaught exceptions to stderr, so once the client dies the EPIPE from
    # that log is itself uncaught and it spins at 100% CPU forever.
    exec ${npx} -y actual-mcp@1.16.0 --enable-write 2>/dev/null
  '';

  # Self-hosted Plane on framework (machines/framework/plane.nix). Its API always
  # needs a token, so on first run mint one for the oldest workspace's owner
  # straight from the local container and cache it; delete the cache to re-mint.
  plane = pkgs.writeShellScript "plane-mcp" ''
    set -eu
    cache="${config.xdg.stateHome}/plane-mcp/env"
    if [ ! -s "$cache" ]; then
      out=$(${pkgs.docker}/bin/docker exec -w /app/backend plane sh -c '
        [ -f /app/plane.env ] && set -a && . /app/plane.env && set +a
        python manage.py shell -c "
    from plane.db.models import Workspace, APIToken
    ws = Workspace.objects.order_by(\"created_at\").first()
    if ws is None:
        raise SystemExit(\"No Plane workspace yet: create one in Plane\")
    t = APIToken.objects.filter(workspace=ws, user=ws.owner, label=\"claude-mcp\", is_active=True).first() or APIToken.objects.create(workspace=ws, user=ws.owner, label=\"claude-mcp\")
    print(\"PLANE_MCP\", ws.slug, t.token)
    "' | ${pkgs.gnugrep}/bin/grep '^PLANE_MCP ')
      mkdir -p "$(dirname "$cache")"
      set -- $out
      (umask 077; printf 'PLANE_WORKSPACE_SLUG=%s\nPLANE_API_KEY=%s\n' "$2" "$3" > "$cache")
    fi
    set -a
    . "$cache"
    set +a
    export PLANE_BASE_URL=http://127.0.0.1
    exec ${pkgs.uv}/bin/uvx --python ${pkgs.python3}/bin/python3 plane-mcp-server==0.3.7 stdio
  '';

  # Plane only runs on hosts with the container (framework).
  hasPlane = osConfig.virtualisation.oci-containers.containers ? plane;

  executorRules = ''
    # Executor tools

    For GitLab requests, start with the Executor MCP server's `search` tool.
    Call it with `query: "gitlab"`, adding terms such as "merge request" or
    "pipeline" to narrow the results. If the primary `executor` connection
    has no match, search the `devtools` Executor
    connection as well. In Claude Code, use ToolSearch if these tools are deferred.

    Executor exposes app tools through `search`, `describe`, and `call`. Use
    the exact path returned by search, inspect its input with describe, and
    pass that path and input to call on the same connection. If a connection
    needs sign-in or neither connection exposes the requested tool, say what
    blocked discovery.
  '';
  ragRules = ''
    # Document library (rag MCP)

    The `rag` MCP server searches Matthew's personal document library, split into
    `work` (manuals, datasheets, specs and other work documents) and `papers`
    (research papers). When a question could be answered by a document he has
    collected, call `search_docs` before answering from memory; `list_docs` shows
    what is indexed. Cite the doc and pages from the results. The full markdown is
    at `/mnt/rag/<markdown>` on the laptop when more context is needed.
  '';

  http = url: {
    type = "http";
    inherit url;
  };
  remote = url: {
    type = "remote";
    inherit url;
  };
  stdio = command: {
    inherit command;
    args = [];
  };
in {
  sops.secrets = lib.genAttrs ["ha-mcp-url" "context7-token" "actual-server-url" "actual-password" "actual-budget-sync-id"] (_: {});

  home.packages = [hypruse];

  programs = {
    claude-code = {
      rules = {
        executor = executorRules;
        rag = ragRules;
      };
      mcpServers =
        {
          nixos = {
            command = lib.head nixos;
            args = lib.tail nixos;
          };
          atlassian = http atlassian;
          # Scholarly works search; OAuth sign-in at openalex.org on first use (/mcp).
          openalex = http "https://mcp.openalex.org/mcp";
          playwright = stdio playwright;
          hypruse = stdio (lib.getExe hypruse) // {env.HYPRUSE_SCREENSHOT_MODE = "image";};
          executor = http executor;
          devtools = http devtools;
          rag = http rag;
        }
        // lib.optionalAttrs hasPlane {
          plane = stdio "${plane}";
        };
    };

    opencode.settings.mcp = {
      nixos = {
        type = "local";
        command = nixos;
      };
      atlassian = remote atlassian;
      context7 = {
        type = "local";
        command = ["sh" "-c" "CONTEXT7_API_KEY=$(cat ${secrets.context7-token.path}) exec npx -y @upstash/context7-mcp@4.5.0"];
      };
      homeAssistant = remote "{file:${secrets.ha-mcp-url.path}}" // {oauth = false;};
      executor = remote executor;
      rag = remote rag;
    };

    pi-coding-agent.context = ragRules;
  };

  home.file.".codex/AGENTS.md".text = executorRules;

  my = {
    # Home-based: claude-home profile only, not work claude.
    claudeHome.mcpServers = {
      homeAssistant = stdio "${homeAssistant}";
      actualBudget = stdio "${actualBudget}";
    };

    codexMcp = {
      playwright = ["--" playwright];
      homeAssistant = ["--" "${homeAssistant}"];
      actualBudget = ["--" "${actualBudget}"];
      hypruse = ["--env" "HYPRUSE_SCREENSHOT_MODE=image" "--" (lib.getExe hypruse)];
      executor = ["--"] ++ mcpRemote executor;
      devtools = ["--"] ++ mcpRemote devtools;
    };

    # pi, Claude Desktop and agy edit these files themselves, so merge rather than own them.
    mutableJson = {
      # agy mirrors claude-home (work + home servers); strip Claude's `type` key for mcp_config.json.
      "${config.home.homeDirectory}/.gemini/config/mcp_config.json".mcpServers =
        lib.mapAttrs (_: server: builtins.removeAttrs server ["type"])
        (config.programs.claude-code.mcpServers // config.my.claudeHome.mcpServers);
      "${config.programs.pi-coding-agent.configDir}/mcp.json".mcpServers =
        {
          rag = {
            url = rag;
            description = "Search Matthew's document library: work documents and research papers";
          };
        }
        // lib.optionalAttrs hasPlane {
          plane = {
            command = "${plane}";
            description = "Self-hosted Plane on framework: projects, work items, cycles and pages";
          };
        };
      "${config.xdg.configHome}/Claude/claude_desktop_config.json".mcpServers.executor = {
        command = npx;
        args = lib.tail (mcpRemote executor);
      };
    };
  };
}
