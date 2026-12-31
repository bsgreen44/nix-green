{ pkgs, lib, config, gazelle, tsui, ... }:

let
  # One global instruction file for every agent harness.
  #
  # Out of the store so it stays editable without a rebuild - agents (and you)
  # append to it. The cost: content is not reproducible from the flake alone.
  # NOT named AGENTS.md, or the harnesses' walk up from cwd would also load it
  # as nix-green's project instructions, twice in this repo.
  # Hardcodes ~/nix-green, as hyprland/home.nix does for the wallpaper.
  agentsContext = config.lib.file.mkOutOfStoreSymlink
    "${config.home.homeDirectory}/nix-green/global-agents.md";

  # The nix-green skill: how to change a setting on this machine (edit the repo,
  # rebuild) rather than the read-only links Home Manager leaves in ~/.config.
  # Out of the store for the same reason as agentsContext. Kept under agents/,
  # not .agents/ or .claude/, so the harnesses don't also find it as a project
  # skill of this repo.
  nixGreenSkill = config.lib.file.mkOutOfStoreSymlink
    "${config.home.homeDirectory}/nix-green/agents/skills/nix-green";

  # Claude Code mod: subscription windows, session usage and API-priced cost.
  # Claude Code loads a plugin folder from ~/.claude/skills/<name> and reloads
  # it on save, so it is out of the store like the skill above.
  usageMonitorMod = config.lib.file.mkOutOfStoreSymlink
    "${config.home.homeDirectory}/nix-green/agents/mods/usage-monitor";

  # VSCodium's settings.json, but writable.
  #
  # Home Manager links it out of the store, so the GUI cannot save anything.
  # Instead, merge `userSettings` below into a real file at activation:
  # Nix-declared keys win on every rebuild, the rest (font, zoom) are yours.
  # Close VSCodium before switching - it rewrites the file from memory.
  vscodiumSettings =
    if pkgs.stdenv.hostPlatform.isDarwin
    then "${config.home.homeDirectory}/Library/Application Support/VSCodium/User/settings.json"
    else "${config.xdg.configHome}/VSCodium/User/settings.json";
  vscodiumDeclared =
    (pkgs.formats.json { }).generate "vscodium-settings-declared"
      config.programs.vscodium.profiles.default.userSettings;
  vscodiumMerge = pkgs.writeShellScript "vscodium-settings-merge" ''
    set -euo pipefail
    PATH=${lib.makeBinPath [ pkgs.jq pkgs.coreutils ]}''${PATH:+:}$PATH

    target="${vscodiumSettings}"
    # Last activation's declared keys, to tell one you dropped from Nix apart
    # from one you set yourself.
    state="${config.xdg.stateHome}/nix-green/vscodium-settings.json"

    mkdir -p "$(dirname "$target")" "$(dirname "$state")"
    # Left over from when Home Manager linked this file.
    if [ -L "$target" ]; then rm -f "$target"; fi
    [ -f "$target" ] || echo "{}" > "$target"
    [ -f "$state" ] || echo "{}" > "$state"

    merged="$(jq -s '
      .[0] as $local | .[1] as $prev | .[2] as $declared
      | (($prev | keys) - ($declared | keys)) as $dropped
      | ($local | delpaths($dropped | map([.]))) * $declared
    ' "$target" "$state" "${vscodiumDeclared}")"

    printf "%s\n" "$merged" > "$target"
    install -m 644 "${vscodiumDeclared}" "$state"
  '';
in

{
  home.packages =
    with pkgs;
    [
      # Cross-platform CLI tools
      bat
      fzf
      wget
      git
      fastfetch
      claude-code
      codex
      wakeonlan
      calcurse
      cmatrix
      cbonsai
      lazygit
      luarocks
      lua51Packages.lua
      herdr # AI coding-agent multiplexer
      pvetui # Proxmox manager tui
    ]
    ++ lib.optionals stdenv.hostPlatform.isLinux [
      brave
      obsidian
      nextcloud-client
      signal-desktop
      localsend
      vlc
      proton-vpn
      herdr-desktop
      herdr-core

      # Linux-only TUIs (skipped on macOS)
      yazi # TUI file manager
      wiremix # audio tui
      bluetui # bluez front-end

      # Linux-only flake packages
      # NetworkManager tui
      gazelle.packages.${pkgs.stdenv.hostPlatform.system}.default

      # Tailscale tui
      (pkgs.runCommand "tsui-wrapped" {
        buildInputs = [ pkgs.makeWrapper ];
      } ''
        makeWrapper ${tsui.packages.${pkgs.stdenv.hostPlatform.system}.tsui}/bin/tsui $out/bin/tsui \
          --prefix LD_LIBRARY_PATH : ${pkgs.lib.makeLibraryPath [
            pkgs.libX11
          ]}
      '')
    ]
    # Null when the distro provides it (see linux/system-apps.nix).
    ++ lib.optional (stdenv.hostPlatform.isLinux && config.green.apps.office.package != null)
      config.green.apps.office.package;

  # bat config
  programs.bat = {
    enable = true;
    config = {
      pager = "never"; # makes bat act like cat
    };
  };

  # btop config
  programs.btop = {
    enable = true;
    settings = {
      theme_background = false;
    };
  };

  programs.vscodium = {
    enable = true;
    package = if pkgs.stdenv.hostPlatform.isLinux then pkgs.vscodium else null;
    profiles.default = {
      extensions = with pkgs.vscode-extensions; [
        anthropic.claude-code
        jnoortheen.nix-ide
      ];
      userSettings = {
        "claudeCode.preferredLocation" = "panel";
        "nix.formatterPath" = "${pkgs.nixpkgs-fmt}/bin/nixpkgs-fmt";
        "[markdown]" = {
          "editor.unicodeHighlight.ambiguousCharacters" = false;
          "editor.unicodeHighlight.invisibleCharacters" = false;
          "diffEditor.ignoreTrimWhitespace" = false;
          "editor.wordWrap" = "on";
          "editor.quickSuggestions" = {
            comments = "off";
            strings = "off";
            other = "off";
          };
        };
      };
    };
  };

  # Unlink settings.json; `vscodiumMerge` above writes it instead.
  home.file.${vscodiumSettings}.enable = lib.mkForce false;
  home.activation.vscodiumSettings =
    lib.hm.dag.entryAfter [ "writeBoundary" ] "run ${vscodiumMerge}";

  # Gazelle config (Linux-only - gazelle is a NetworkManager TUI)
  programs.gazelle = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
    enable = true;
    settings = {
      theme = "nord"; # choose your theme
    };
  };

  programs.clock-rs = {
    enable = true;
    settings = {
      general = {
        color = "green";
        interval = 250;
        blink = false;
        bold = true;
      };
      position = {
        horizontal = "center";
        vertical = "center";
      };
      date = {
        fmt = "%A, %B %d, %Y";
        use_12h = true;
        utc = false;
        hide_seconds = false;
      };
    };
  };

  # Global agent instructions. One file, every harness. See `agentsContext` above
  # for why it is an out-of-store symlink and why it is not called AGENTS.md.
  home.file.".claude/CLAUDE.md".source = agentsContext;      # Claude Code
  home.file.".codex/AGENTS.md".source = agentsContext;       # Codex CLI, $CODEX_HOME
  xdg.configFile."opencode/AGENTS.md".source = agentsContext;

  # UsageNow (menu bar app) reads Codex limits through `codex app-server`, but
  # only looks for the CLI in ~/.local/bin, Homebrew and app bundles - never in
  # the Nix profile, so without this link Codex shows "Usage limits unavailable".
  home.file.".local/bin/codex" = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    source = "${pkgs.codex}/bin/codex";
  };

  # Agent skills. opencode reads both of these directories, so it needs no third link.
  home.file.".claude/skills/nix-green".source = nixGreenSkill;  # Claude Code
  home.file.".agents/skills/nix-green".source = nixGreenSkill;  # Codex CLI

  # Claude Code mods.
  home.file.".claude/skills/usage-monitor".source = usageMonitorMod;

  # opencode
  programs.opencode = {
    enable = true;
    settings = {
      model = "openai/gpt-6-astra";
      small_model = "openai/gpt-6-luna";
      default_agent = "plan";
      agent = {
        plan.model = "openai/gpt-6-astra";
        general.model = "openai/gpt-6-astra";
        explore.model = "openai/gpt-6-luna";
        scout.model = "openai/gpt-6-luna";
      };

      autoupdate = false;

      # Local models via LM Studio on the Mac, selectable at runtime with /models.
      provider = lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
        lmstudio = {
          npm = "@ai-sdk/openai-compatible";
          name = "LM Studio";
          options = {
            baseURL = "http://127.0.0.1:1234/v1";
          };
          models = {
            "qwen/qwen3.6-35b-a3b" = {
              name = "Qwen3.6 35B-A3B";
            };
            "qwen/qwen3.8-27b" = {
              name = "Qwen3.8 27B";
            };
          };
        };
      };
    };
  };
}
