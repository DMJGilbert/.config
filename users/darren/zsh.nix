{
  config,
  pkgs,
  lib,
  ...
}: let
  llamaSwapUrl = "http://127.0.0.1:${toString config.local.llama-swap.port}";
in {
  programs.zsh = {
    enable = true;
    history = rec {
      expireDuplicatesFirst = true;
      ignoreDups = true;
      ignoreSpace = true;
      size = 1000000;
      save = size;
      path = "$HOME/.local/share/zsh/history";
    };
    autosuggestion = {enable = true;};
    enableCompletion = true;
    completionInit = "autoload -Uz compinit && compinit -u";
    initContent = lib.mkMerge [
      (lib.mkBefore ''
        # Homebrew PATH for macOS (Apple Silicon and Intel)
        if [[ -f /opt/homebrew/bin/brew ]]; then
          eval "$(/opt/homebrew/bin/brew shellenv)"
        elif [[ -f /usr/local/bin/brew ]]; then
          eval "$(/usr/local/bin/brew shellenv)"
        fi

        # Enable Claude Code LSP integration
        export ENABLE_LSP_TOOL=1

        autoload -U up-line-or-beginning-search
        autoload -U down-line-or-beginning-search
        zle -N up-line-or-beginning-search
        zle -N down-line-or-beginning-search
        bindkey "^[[A" up-line-or-beginning-search # Up
        bindkey "^[[B" down-line-or-beginning-search # Down

        # Warn about missing sops secrets
        _claude_check_secrets() {
          local secret_names=(
            GITHUB_PERSONAL_ACCESS_TOKEN
            HASS_HOST HASS_TOKEN
            OBSIDIAN_API_KEY OBSIDIAN_HOST OBSIDIAN_PORT
          )
          local missing_secrets=()
          for s in "''${secret_names[@]}"; do
            [[ ! -r /run/secrets/$s ]] && missing_secrets+=("$s")
          done
          if (( ''${#missing_secrets[@]} > 0 )); then
            echo "⚠️  Missing secrets: ''${missing_secrets[*]}" >&2
            echo "   Some MCP servers may not work. Rebuild your config to decrypt secrets." >&2
          fi
        }

        _claude_export_secrets() {
          export GITHUB_PERSONAL_ACCESS_TOKEN="$(cat /run/secrets/GITHUB_PERSONAL_ACCESS_TOKEN 2>/dev/null)"
          export HASS_HOST="$(cat /run/secrets/HASS_HOST 2>/dev/null)"
          export HASS_TOKEN="$(cat /run/secrets/HASS_TOKEN 2>/dev/null)"
          export OBSIDIAN_API_KEY="$(cat /run/secrets/OBSIDIAN_API_KEY 2>/dev/null)"
          export OBSIDIAN_HOST="$(cat /run/secrets/OBSIDIAN_HOST 2>/dev/null)"
          export OBSIDIAN_PORT="$(cat /run/secrets/OBSIDIAN_PORT 2>/dev/null)"
        }

        # Claude Code with MCP secrets (reads from sops-nix decrypted files)
        claude-mcp() {
          _claude_check_secrets
          (
            _claude_export_secrets
            claude "$@"
          )
        }

        # Claude Code against the local llama-swap server. Every model alias maps
        # to the local model so subagents (Explore uses haiku) stay local too.
        # MCP servers are skipped: their tool schemas are prefill the Mac pays
        # for on every cold prompt. Pass --mcp-config to opt back in.
        # Usage: ccode-local [claude args]   LOCAL_MODEL=<name> overrides the model
        claude-local() {
          if ! curl -s --max-time 1 ${llamaSwapUrl}/v1/models >/dev/null 2>&1; then
            echo "⚠️  llama-swap not running. Check: launchctl list | grep llama-swap" >&2
            return 1
          fi

          local model="''${LOCAL_MODEL:-qwen3.6}"
          (
            _claude_export_secrets
            # An API key from the environment would take precedence over the
            # local token and send requests to the wrong auth path.
            unset ANTHROPIC_API_KEY
            export ANTHROPIC_BASE_URL="${llamaSwapUrl}"
            export ANTHROPIC_AUTH_TOKEN="local"
            export ANTHROPIC_MODEL="$model"
            export ANTHROPIC_DEFAULT_OPUS_MODEL="$model"
            export ANTHROPIC_DEFAULT_SONNET_MODEL="$model"
            export ANTHROPIC_DEFAULT_HAIKU_MODEL="$model"
            export CLAUDE_CODE_SUBAGENT_MODEL="$model"
            # Claude Code assumes 200k for an unknown model; llama-server's slot
            # holds 128k, so compact against that or requests start failing.
            export CLAUDE_CODE_AUTO_COMPACT_WINDOW=131072
            # The per-request attribution header changes the prompt prefix, which
            # defeats llama-server's prompt cache and re-prefills every turn.
            export CLAUDE_CODE_ATTRIBUTION_HEADER=0
            export CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1
            claude --strict-mcp-config "$@"
          )
        }

        # Worktree for an unattended opencode run. opencode-web's sandbox cannot
        # write the git metadata that ties a worktree to its repository, so it
        # is made here; .claude/worktrees is where the sandbox lets the agent
        # write a checkout. Open the printed path in the web UI and merge the
        # overnight/<name> branch when the run is done.
        # Usage: ocwt <name>    ocwt-rm <name>
        _ocwt_root() {
          local common
          common=$(git rev-parse --path-format=absolute --git-common-dir) || return 1
          dirname "$common"
        }
        ocwt() {
          [ -n "$1" ] || { echo "usage: ocwt <name>" >&2; return 1; }
          local root
          root=$(_ocwt_root) || return 1
          git -C "$root" worktree add -b "overnight/$1" "$root/.claude/worktrees/$1" || return 1
          echo "$root/.claude/worktrees/$1"
        }
        ocwt-rm() {
          [ -n "$1" ] || { echo "usage: ocwt-rm <name>" >&2; return 1; }
          local root
          root=$(_ocwt_root) || return 1
          git -C "$root" worktree remove "$root/.claude/worktrees/$1"
        }
      '')
      # Claude Code snapshots this shell's aliases and options for its Bash
      # tool, where the interactive replacements (eza, bat, dust, procs) break
      # standard flags and output, and zsh's nomatch/equals options turn
      # unquoted globs and `===` separators into errors.
      (lib.mkAfter ''
        if [[ -n $CLAUDECODE ]]; then
          unalias ls ll la lt lta cat du df ps top 2>/dev/null
          unsetopt nomatch equals
        fi
      '')
    ];
    shellAliases = {
      # Claude Code (using 'ccode' to avoid conflict with C compiler 'cc')
      ccode = "claude-mcp";
      ccode-local = "claude-local";

      # Navigation
      ".." = "cd ..";
      "..." = "cd ../..";
      "...." = "cd ../../..";

      # Eza (better ls)
      ls = "eza";
      ll = "eza -la --git";
      la = "eza -a";
      lt = "eza --tree --level=2";
      lta = "eza --tree --level=2 -a";

      # Modern replacements
      cat = "bat";
      du = "dust";
      df = "duf";
      ps = "procs";
      top = "btop";

      # Git shortcuts
      g = "git";
      ga = "git add";
      gc = "git commit";
      gca = "git commit --amend";
      gco = "git checkout";
      gd = "git diff";
      gp = "git push";
      gpl = "git pull";
      gst = "git status";
      gl = "git lg";

      # Editors
      vim = "nvim";
      v = "nvim";

      # Misc
      c = "clear";
      reload = "source ~/.zshrc";
      path = "echo $PATH | tr ':' '\\n'";
    };
    plugins = [
      {
        name = "fast-syntax-highlighting";
        file = "fast-syntax-highlighting.plugin.zsh";
        src = "${pkgs.zsh-fast-syntax-highlighting}/share/zsh/site-functions";
      }
      {
        name = "zsh-nix-shell";
        file = "nix-shell.plugin.zsh";
        src = pkgs.fetchFromGitHub {
          owner = "chisui";
          repo = "zsh-nix-shell";
          rev = "v0.5.0";
          sha256 = "0za4aiwwrlawnia4f29msk822rj9bgcygw6a8a6iikiwzjjz0g91";
        };
      }
    ];
  };
}
