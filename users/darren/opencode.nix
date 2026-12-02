{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (pkgs.stdenv.hostPlatform) isDarwin;
  webPort = 4096;
  home = config.home.homeDirectory;
  stateDir = "${home}/.local/state/opencode-web";
  projectRoot = "${home}/Developer/dmjgilbert";
  project = lib.escapeRegex projectRoot;
  # The web server's own opencode data, state and cache. Kept apart from the
  # terminal opencode's, which loads LSP binaries and plugins from its data
  # dir unsandboxed, so nothing written here runs outside the sandbox.
  sandboxXdg = "${home}/.local/share/opencode-web";
  # Home Assistant webhook URL for plugins/overnight.ts, kept out of the repo.
  # The sandbox may read it but not write it, so the agent cannot redirect
  # notifications; the webhook can only send them.
  notifyUrlFile = "${stateDir}/notify-url";
  # Nix renders keys sorted and opencode applies the last matching pattern,
  # so each deny sorts after the broader pattern it narrows.
  bashRules = {
    "*" = "allow";
    # In-place rewrites belong to the edit tool, which fails loudly on a stale
    # match instead of corrupting the file.
    "perl -i*" = "deny";
    "perl -ni*" = "deny";
    "perl -pi*" = "deny";
    "sed -i*" = "deny";
    "sed * -i*" = "deny";
    "git commit *" = "ask";
    "git -C *" = "ask";
    "git -c *gpg*" = "deny";
    "git -c *hooksPath*" = "deny";
    "git commit *--no-gpg-sign*" = "deny";
    "git commit *--no-verify*" = "deny";
    "git commit -n*" = "deny";
    "git commit * -n*" = "deny";
    "git config *" = "ask";
    "git config *--global*" = "deny";
    "git config *--unset*" = "deny";
    "git config *gpgsign*" = "deny";
    "git config *gpgSign*" = "deny";
    # A leading variable (GIT_CONFIG_*, GIT_COMMITTER_*) hides the git command
    # from the patterns above.
    "GIT_*" = "ask";
    "git push *" = "ask";
    "git push * +*" = "deny";
    "git push *--force*" = "deny";
    "git push * -f*" = "deny";
    "git push --force*" = "deny";
    "git push -f*" = "deny";
    "git reset *" = "ask";
    "git rebase *" = "ask";
    "git checkout *" = "ask";
    "git restore *" = "ask";
    "git clean *" = "ask";
    # The asks start `rm *` so the scratch allows (`rm -rf "$TMPDIR/…`) sort
    # after them; guard.ts blocks an allowed delete that also names other
    # targets or climbs out with `..`.
    "rm *-rf*" = "ask";
    "rm *-fr*" = "ask";
    "rm *-Rf*" = "ask";
    "rm *-r *" = "ask";
    "rm -rf $TMPDIR/*" = "allow";
    "rm -rf \"$TMPDIR/*" = "allow";
    "rm -rf ${sandboxXdg}/tmp/*" = "allow";
    "rm -rf \"${sandboxXdg}/tmp/*" = "allow";
    "sudo *" = "deny";
    "dd *" = "deny";
  };
  # Unattended agents: an ask would wait until morning, so each becomes a deny
  # the agent reports as blocked.
  unattendedBash = lib.mapAttrs (_: action:
    if action == "ask"
    then "deny"
    else action)
  bashRules;
  # A main agent has no search tools; it asks the explore subagent instead.
  noSearchTools = {
    glob = "deny";
    grep = "deny";
    list = "deny";
  };

  # Seatbelt profile for the web server and every process it spawns, the
  # boundary behind opencode's external_directory permission (which only sees
  # paths named in a tool call). Rules later in the profile take precedence.
  #
  # - Reads under $HOME are denied except the project and what opencode, git
  #   and Node need; outside $HOME stays readable for the Nix store and system.
  # - Writes go only to the project, the web server's own XDG dirs and tool
  #   caches. Within the project, the config that unsandboxed tools load on
  #   their own is not writable: git config and hooks and anything that
  #   redirects git to another gitdir, pre-commit and husky hooks, cargo
  #   config (cargo reads every ancestor's .cargo, and HOME is the project
  #   root), editor tasks, Claude Code/opencode/direnv/MCP config, and the
  #   CLAUDE.md/AGENTS.md instructions agents load. Claude Code's agent
  #   worktrees under .claude/worktrees are project checkouts, so they are
  #   writable, with the same denies inside them. The Obsidian vault is
  #   read-only: Obsidian runs its plugin code unsandboxed, and it holds
  #   Claude Code's agent memory.
  # - LaunchServices, AppleEvents, launchctl and Unix sockets (ssh-agent,
  #   zellij, tmux) would start or drive processes outside the sandbox. That
  #   includes the Nix daemon: darren is a trusted user, so a client may set
  #   options such as post-build-hook that the daemon runs as root. Nix
  #   builds and dev shells therefore do not work inside the web agent.
  #
  # Not contained: outbound network (npm, the wiki refreshes), so anything
  # readable can leave the machine; and project code itself, which runs
  # unsandboxed whenever you run its scripts, tests or Nix dev shell.
  sandboxProfile = pkgs.writeText "opencode-web.sb" ''
    (version 1)
    (allow default)

    (deny file-read* (subpath "${home}"))
    (allow file-read-metadata (subpath "${home}"))
    (allow file-read*
      (literal "${home}/Library/Preferences/.GlobalPreferences.plist")
      (literal "${notifyUrlFile}")
      (subpath "${projectRoot}")
      (subpath "${sandboxXdg}")
      (subpath "${home}/.config/opencode")
      (subpath "${home}/.config/git")
      (subpath "${home}/.nix-profile")
      (subpath "${home}/.local/state/nix")
      (subpath "${home}/.local/state/home-manager")
      (subpath "${home}/.npm")
      (subpath "${home}/.bun")
      (subpath "${home}/.gradle"))

    (deny file-write*)
    (allow file-write*
      (subpath "${projectRoot}")
      (subpath "${sandboxXdg}")
      (subpath "${home}/.npm/_cacache")
      (subpath "${home}/.npm/_logs")
      (subpath "${home}/.bun/install/cache")
      (subpath "${home}/.gradle/caches")
      (subpath "/private/tmp")
      (subpath "/private/var/folders")
      (literal "/dev/null")
      (literal "/dev/ptmx")
      (literal "/dev/dtracehelper")
      (regex #"^/dev/tty")
      (regex #"^/dev/fd/"))
    (deny file-write*
      (regex #"^${project}/(.+/)?\.(opencode|claude)(/|$)"))
    (allow file-write*
      (regex #"^${project}/(.+/)?\.claude/worktrees/[^/]+/"))
    (deny file-write*
      (regex #"^${project}/(.+/)?\.claude/worktrees/[^/]+/(.+/)?\.(opencode|claude)(/|$)")
      (subpath "${projectRoot}/vault")
      (regex #"^${project}/(.+/)?\.git$")
      (regex #"^${project}/(.+/)?\.git/(.+/)?(config|hooks)(/|$)")
      (regex #"^${project}/(.+/)?\.git/(.+/)?(commondir|gitdir|config\.worktree)$")
      (regex #"^${project}/(.+/)?(CLAUDE|AGENTS)(\.local)?\.md$")
      (regex #"^${project}/(.+/)?\.(mcp\.json|envrc|pre-commit-config\.yaml)$")
      (regex #"^${project}/(.+/)?opencode\.jsonc?$")
      (regex #"^${project}/(.+/)?\.cargo/config(\.toml)?$")
      (regex #"^${project}/(.+/)?\.(husky|vscode)(/|$)"))

    (deny file-read* file-write*
      (subpath "/private/var/run/secrets")
      (subpath "/private/var/run/secrets.d"))

    (deny process-exec
      (literal "/usr/bin/open")
      (literal "/usr/bin/osascript")
      (literal "/bin/launchctl"))
    (deny appleevent-send)
    (deny mach-lookup
      (global-name "com.apple.coreservices.launchservicesd")
      (global-name-prefix "com.apple.lsd."))

    (deny network-outbound (remote unix-socket (path-regex #"^/")))
    (allow network-outbound
      (remote unix-socket (path-literal "/private/var/run/mDNSResponder"))
      (remote unix-socket (path-literal "/private/var/run/syslog")))
  '';

  # Serves the web UI on this Mac's tailnet address only: reachable from the
  # phone wherever it is, never from whatever Wi-Fi the laptop is on, and
  # WireGuard encrypts the plain-HTTP basic auth. Basic auth still matters,
  # since anyone on the tailnet would otherwise get a shell. The password is
  # generated once and read from `${stateDir}/password`.
  opencodeWeb = pkgs.writeShellApplication {
    name = "opencode-web";
    runtimeInputs = [config.programs.opencode.package pkgs.coreutils pkgs.openssl pkgs.tailscale];
    text = ''
      umask 077
      mkdir -p ${lib.escapeShellArg stateDir}
      password_file=${lib.escapeShellArg "${stateDir}/password"}
      [ -s "$password_file" ] || openssl rand -hex 16 > "$password_file"
      OPENCODE_SERVER_PASSWORD="$(cat "$password_file")"
      export OPENCODE_SERVER_PASSWORD
      export XDG_DATA_HOME=${lib.escapeShellArg "${sandboxXdg}/data"}
      export XDG_STATE_HOME=${lib.escapeShellArg "${sandboxXdg}/state"}
      export XDG_CACHE_HOME=${lib.escapeShellArg "${sandboxXdg}/cache"}
      # Scratch space opencode's external_directory rule lets the agent use,
      # so temporary files stay out of the repo.
      export TMPDIR=${lib.escapeShellArg "${sandboxXdg}/tmp"}
      mkdir -p "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$XDG_CACHE_HOME" "$TMPDIR"

      # The folder picker starts at $HOME and resolves every entry, which the
      # sandbox refuses outside the project, so HOME is the project root.
      # Tool homes that would otherwise follow it are pinned to the real ones.
      export XDG_CONFIG_HOME=${lib.escapeShellArg "${home}/.config"}
      export OPENCODE_DISABLE_CLAUDE_CODE_SKILLS=1
      # launchd's PATH lacks the Nix profiles, so the agent's shell and the
      # formatter would find no node, cargo, alejandra or prettier. They go
      # first so Nix git and python3 win over Apple's /usr/bin stubs.
      export PATH="/etc/profiles/per-user/${config.home.username}/bin:${home}/.nix-profile/bin:/run/current-system/sw/bin:$PATH"
      export npm_config_cache=${lib.escapeShellArg "${home}/.npm"}
      export BUN_INSTALL_CACHE_DIR=${lib.escapeShellArg "${home}/.bun/install/cache"}
      export GRADLE_USER_HOME=${lib.escapeShellArg "${home}/.gradle"}
      # The real ~/.cargo and ~/.pub-cache are unreadable here; without these
      # the caches would follow HOME into the project root.
      export CARGO_HOME=${lib.escapeShellArg "${sandboxXdg}/cargo"}
      export PUB_CACHE=${lib.escapeShellArg "${sandboxXdg}/pub-cache"}
      export OPENCODE_NOTIFY_URL_FILE=${lib.escapeShellArg notifyUrlFile}
      export HOME=${lib.escapeShellArg projectRoot}

      # Empty until tailscaled is up; exiting lets launchd retry later.
      tailnet_ip="$(tailscale ip -4 2>/dev/null | head -n 1 || true)"
      if [ -z "$tailnet_ip" ]; then
        echo "no tailnet address yet; retrying" >&2
        exit 1
      fi

      exec /usr/bin/sandbox-exec -f ${sandboxProfile} \
        opencode web --hostname "$tailnet_ip" --port ${toString webPort}
    '';
  };
in
  lib.mkIf isDarwin {
    programs.opencode = {
      enable = true;
      # llm-agents.nix tracks opencode releases daily; nixpkgs lags weeks.
      package = pkgs.llm-agents.opencode;
      settings = {
        "$schema" = "https://opencode.ai/config.json";
        model = "llama-swap/qwen3.6";
        # No small_model: titles and summaries then use the session's model.
        # A separate small model would make llama-swap unload the session's
        # model, which is minutes of reload for the dense ones.
        autoupdate = false;
        share = "disabled";
        # A single read or search may otherwise return 50 KB (~13k tokens),
        # enough for two calls to overflow the model's context before
        # compaction runs. Longer output is saved to a file the model pages.
        tool_output = {
          max_lines = 400;
          max_bytes = 12288;
        };
        # Pruning swaps old tool output for a placeholder, which changes the
        # start of the prompt; on a hybrid model llama.cpp then re-prefills
        # from the last checkpoint before it (13 min at 50k tokens on Qwen3.8).
        compaction.prune = false;
        # Claude Code agent worktrees are full checkouts of the project;
        # watching them multiplies every file event.
        watcher.ignore = [".claude/worktrees/**"];
        permission = {
          # Tool calls stay inside the project opencode was opened on, plus
          # the web server's scratch dir ($TMPDIR in opencode-web).
          external_directory = {
            "*" = "deny";
            "${sandboxXdg}/tmp/*" = "allow";
          };
          read = {
            "*" = "allow";
            "*.env" = "deny";
            "*.env.*" = "deny";
            "*.env.example" = "allow";
          };
          # A tool whose last matching rule is deny is not offered to the
          # model, which shortens every prompt and removes distractions.
          webfetch = "deny";
          todowrite = "deny";
          bash = bashRules;
        };
        # One formatter for every language, shared with Claude Code's
        # PostToolUse hook. The built-ins are switched off because they either
        # duplicate it or format repos that never opted in; shell scripts stay
        # unformatted, as they are under Claude Code.
        formatter =
          {
            format-file = {
              command = ["${./config/claude/scripts/format-file.sh}" "$FILE"];
              extensions = [".nix" ".rs" ".ts" ".tsx" ".js" ".jsx" ".mjs" ".cjs" ".css" ".scss" ".html" ".json" ".jsonc" ".md" ".yaml" ".yml" ".dart" ".lua" ".py"];
            };
          }
          // lib.genAttrs ["prettier" "biome" "rustfmt" "cargofmt" "nixfmt" "dart" "ruff" "uv" "shfmt"] (_: {disabled = true;});
        agent = {
          # prompt replaces opencode's ~1,300-word default system prompt with
          # a short one built around a worked read/edit/test example; AGENTS.md
          # and skills are still added. On the last step the agent must reply
          # in text, which hands a drifting session back to the user.
          # Main agents delegate searching and test runs to subagents, which
          # start from a fresh context and return only a short report: output
          # speed falls as the main context grows (6.3 tok/s at 8k tokens,
          # 4.0 at 107k on Qwen3.8). plugins/delegate.ts blocks the bash
          # equivalents. A subagent without a model runs on its caller's, so
          # llama-swap never swaps models for one.
          build = {
            prompt = "{file:./prompts/build.txt}";
            steps = 80;
            permission =
              noSearchTools
              // {
                task = {
                  "*" = "deny";
                  explore = "allow";
                  general = "allow";
                  reviewer = "allow";
                  tester = "allow";
                };
              };
          };
          # Unattended runs. A dispatcher: each checklist item goes to worker
          # in a fresh context, then tester re-runs worker's check, so this
          # session only ever holds the plan and the reports.
          # plugins/overnight.ts continues the session between items.
          # doom_loop (a tool call repeated three times) and question ask by
          # default.
          overnight = {
            description = "Works through a docs/plans checklist unattended through subagents; never waits for approval";
            mode = "primary";
            model = "llama-swap/qwen3.8-27b";
            prompt = "{file:./prompts/overnight.txt}";
            steps = 30;
            permission =
              noSearchTools
              // {
                # Exact patterns: a wildcard would also admit write flags
                # such as --output.
                bash = {
                  "*" = "deny";
                  "git diff --stat" = "allow";
                  "git status" = "allow";
                  "git status --short" = "allow";
                };
                edit = {
                  "*" = "deny";
                  "docs/plans/*" = "allow";
                };
                doom_loop = "deny";
                question = "deny";
                task = {
                  "*" = "deny";
                  explore = "allow";
                  tester = "allow";
                  worker = "allow";
                };
              };
          };
          explore = {
            description = "Answers one question about the codebase: where something is, how it works. Returns a short answer and path:line locations only. Ask one specific question per call.";
            prompt = "{file:./prompts/explore.txt}";
            steps = 30;
          };
          tester = {
            description = "Runs the exact test, build, type-check or lint commands you give it and returns only pass/fail and the failures with file:line. Never edits.";
            mode = "subagent";
            prompt = "{file:./prompts/tester.txt}";
            steps = 15;
            permission = {
              bash = unattendedBash;
              edit = "deny";
            };
          };
          worker = {
            description = "Does one plan checklist item unattended in a fresh context: reads, edits, tests. Returns a RESULT report.";
            mode = "subagent";
            prompt = "{file:./prompts/worker.txt}";
            steps = 120;
            permission = {
              bash = unattendedBash;
              doom_loop = "deny";
              question = "deny";
            };
          };
          # The built-in plan agent blocks the edit tool but not file writes
          # through bash.
          plan = {
            steps = 25;
            permission =
              noSearchTools
              // {
                bash = {
                  "*" = "ask";
                  "git diff*" = "allow";
                  "git log*" = "allow";
                  "git show*" = "allow";
                  "git status*" = "allow";
                  "ls*" = "allow";
                };
                task = {
                  "*" = "deny";
                  explore = "allow";
                  reviewer = "allow";
                };
              };
          };
        };
        provider.llama-swap = {
          npm = "@ai-sdk/openai-compatible";
          name = "llama-swap (local)";
          options.baseURL = "http://127.0.0.1:${toString config.local.llama-swap.port}/v1";
          models = {
            "qwen3.6" = {
              name = "Qwen3.6 35B-A3B";
              reasoning = true;
              tool_call = true;
              # One llama-server slot: --parallel 2 splits the 262144 context
              # set in machines/ryukyu.nix into two of 131072.
              limit = {
                context = 131072;
                output = 16384;
              };
            };
            "qwen3.6:fast" = {
              name = "Qwen3.6 35B-A3B (no thinking)";
              tool_call = true;
              limit = {
                context = 131072;
                output = 8192;
              };
            };
            "qwen3.8-27b" = {
              name = "Qwen3.8 27B (dense, slow)";
              reasoning = true;
              tool_call = true;
              limit = {
                context = 131072;
                output = 16384;
              };
            };
            "qwen3.8-27b-ngram" = {
              name = "Qwen3.8 27B (n-gram speculation, trial)";
              reasoning = true;
              tool_call = true;
              limit = {
                context = 131072;
                output = 16384;
              };
            };
          };
        };
      };
      # The conventions Claude Code imports from its CLAUDE.md, without
      # CLAUDE.md's Claude-only orchestration rules, which a local model cannot
      # act on and pays for in prefill on every cold prompt. Project
      # AGENTS.md/CLAUDE.md files are still read.
      context = ./config/conventions.md;
      # Native replacements for the Claude Code skills, which reference tools
      # opencode lacks; OPENCODE_DISABLE_CLAUDE_CODE_SKILLS keeps those out.
      skills = ./config/opencode/skills;
      agents = ./config/opencode/agents;
      commands = ./config/opencode/commands;
      tui.theme = "catppuccin-frappe";
    };

    home.sessionVariables.OPENCODE_DISABLE_CLAUDE_CODE_SKILLS = "1";

    # home-manager's opencode module has no option for plugins or prompt files.
    xdg.configFile = {
      "opencode/plugins".source = ./config/opencode/plugins;
      "opencode/prompts".source = ./config/opencode/prompts;
    };

    launchd.agents.opencode-web = {
      enable = true;
      config = {
        ProgramArguments = ["${opencodeWeb}/bin/opencode-web"];
        WorkingDirectory = projectRoot;
        KeepAlive = true;
        RunAtLoad = true;
        ThrottleInterval = 30;
        # Outside /private/tmp, which every user can read and the sandboxed
        # agent can write.
        StandardOutPath = "${home}/Library/Logs/opencode-web.log";
        StandardErrorPath = "${home}/Library/Logs/opencode-web.log";
        # opencode reads its config only at start, and home-manager restarts
        # an agent only when its plist changes. Hashing the config into the
        # plist makes a config-only change restart the server on rebuild. The
        # copied directory is content-addressed, so unrelated repo edits leave
        # the hash alone.
        EnvironmentVariables.OPENCODE_CONFIG_HASH = builtins.hashString "sha256" (
          builtins.unsafeDiscardStringContext (builtins.toJSON {
            inherit (config.programs.opencode) settings tui;
            conventions = builtins.hashFile "sha256" ./config/conventions.md;
            kit = builtins.path {
              path = ./config/opencode;
              name = "opencode-kit";
            };
          })
        );
      };
    };
  }
