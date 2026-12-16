{
  lib,
  osConfig,
  pkgs,
  ...
}: let
  # Work apps open links in the work profile.
  firefoxWork = pkgs.writeShellScriptBin "firefox-work" ''
    exec ${pkgs.firefox}/bin/firefox -P work --name=firefox-work "$@"
  '';
  glab = pkgs.writeShellScriptBin "glab" ''
    exec env BROWSER=${firefoxWork}/bin/firefox-work ${pkgs.glab}/bin/glab "$@"
  '';
  slackXdgOpen = pkgs.writeShellScriptBin "xdg-open" ''
    exec ${firefoxWork}/bin/firefox-work "$@"
  '';
  slack = pkgs.writeShellScriptBin "slack" ''
    exec env PATH="${slackXdgOpen}/bin:$PATH" ${pkgs.slack}/bin/slack "$@"
  '';

  lock-false = {
    Value = false;
    Status = "locked";
  };
  lock-true = {
    Value = true;
    Status = "locked";
  };
  useTailscaleSearch = osConfig.networking.hostName == "framework";
  searxngUrl =
    if useTailscaleSearch
    then "https://nas.alligator-beaver.ts.net/searxng"
    else "http://192.168.1.10:8129";
  search = {
    default =
      if useTailscaleSearch
      then "SearXNG"
      else null;
    engines.SearXNG = {
      urls = [{template = "${searxngUrl}/search?q={searchTerms}";}];
      icon = "${searxngUrl}/static/themes/simple/img/favicon.png";
      definedAliases = ["@searx"];
    };
    force = true;
  };
  searxngTheme = lib.optionalAttrs useTailscaleSearch {
    settings."toolkit.legacyUserProfileCustomizations.stylesheets" = true;
    userContent = ''
      @-moz-document url-prefix("${searxngUrl}/") {
        ${builtins.readFile ./searxng-mocha.css}
      }
    '';
  };
in {
  programs = {
    firefox = {
      enable = true;
      configPath = ".mozilla/firefox";
      policies = {
        DisableTelemetry = true;
        DisableFirefoxStudies = true;
        DisablePocket = true;
        DisableFirefoxAccounts = false;
        NoDefaultBookmarks = true;
        OfferToSaveLogins = false;
        OfferToSaveLoginsDefault = false;
        PasswordManagerEnabled = false;
        SanitizeOnShutdown = {
          Cache = false;
          Cookies = false;
          Downloads = true;
          FormData = true;
          History = true;
          Sessions = true;
          SiteSettings = true;
          OfflineApps = true;
          Locked = true;
        };
        FirefoxHome = {
          Search = true;
          Pocket = false;
          Snippets = false;
          TopSites = false;
          Highlights = false;
        };
        Homepage = {
          URL = "https://search.brave.com";
          Locked = true;
        };
        Preferences = {
          "browser.theme.content-theme" = "dark";
          "extensions.activeThemeID" = "firefox-compact-dark@mozilla.org";
          "browser.contentblocking.category" = {
            Value = "strict";
            Status = "locked";
          };
          "extensions.pocket.enabled" = lock-false;
          "extensions.screenshots.disabled" = lock-true;
          "browser.topsites.contile.enabled" = lock-false;
          "browser.formfill.enable" = lock-false;
          "browser.search.suggest.enabled" = lock-false;
          "browser.search.suggest.enabled.private" = lock-false;
          "browser.urlbar.suggest.searches" = lock-false;
          "browser.urlbar.showSearchSuggestionsFirst" = lock-false;
          "browser.newtabpage.activity-stream.feeds.section.topstories" = lock-false;
          "browser.newtabpage.activity-stream.feeds.snippets" = lock-false;
          "browser.newtabpage.activity-stream.section.highlights.includePocket" = lock-false;
          "browser.newtabpage.activity-stream.section.highlights.includeBookmarks" = lock-false;
          "browser.newtabpage.activity-stream.section.highlights.includeDownloads" = lock-false;
          "browser.newtabpage.activity-stream.section.highlights.includeVisited" = lock-false;
          "browser.newtabpage.activity-stream.showSponsored" = lock-false;
          "browser.newtabpage.activity-stream.system.showSponsored" = lock-false;
          "browser.newtabpage.activity-stream.showSponsoredTopSites" = lock-false;
          "svg.context-properties.content.enabled" = lock-false;
        };
        ExtensionSettings =
          with builtins;
          let
            extension = shortId: uuid: {
              name = uuid;
              value = {
                install_url = "https://addons.mozilla.org/en-US/firefox/downloads/latest/${shortId}/latest.xpi";
                installation_mode = "force_installed";
              };
            };
          in
            listToAttrs [
              (extension "ublock-origin" "uBlock0@raymondhill.net")
              (extension "bitwarden-password-manager" "{446900e4-71c2-419f-a6a7-df9c091e268b}")
              (extension "youtube-shorts-block" "{34daeb50-c2d2-4f14-886a-7160b24d66a4}")
              (extension "sponsorblock" "sponsorBlocker@ajay.app")
              (extension "toolkit-for-ynab" "{4F1FB113-D7D8-40AE-A5BA-9300EAEA0F51}")
              (extension "nicothin-dark-theme" "{99c277af-d778-4a0b-9faa-b1d8165f0a55}")
              (extension "nicothin-space" "{22b0eca1-8c02-4c0d-a5d7-6604ddd9836e}")
              (extension "proxy-toggle" "{0c3ab5c8-57ac-4ad8-9dd1-ee331517884d}")
              (extension "vimium-ff" "{d7742d87-e61d-4b78-b8a1-b469842139fa}")
              (extension "web-clipper-obsidian" "clipper@obsidian.md")
            ];
      };
      profiles = lib.mapAttrs (name: id:
        {
          inherit id name search;
          isDefault = id == 0;
        }
        // searxngTheme) {
        home = 0;
        work = 1;
      };
    };
  };

  home.packages = [firefoxWork glab slack];

  xdg.desktopEntries.slack = {
    name = "Slack";
    comment = "Slack Desktop";
    genericName = "Slack Client for Linux";
    exec = "${slack}/bin/slack %U";
    icon = "slack";
    type = "Application";
    startupNotify = true;
    categories = ["Network" "InstantMessaging"];
    mimeType = ["x-scheme-handler/slack"];
  };
}
