{
  config,
  lib,
  pkgs,
  isDarwin,
  isLinux,
  ...
}: let
  cfg = config.local.features.llama-swap;

  modelOptions = {
    options = {
      repo = lib.mkOption {
        type = lib.types.str;
        description = "Hugging Face repository holding the GGUF file.";
        example = "unsloth/Qwen3.6-35B-A3B-GGUF";
      };
      file = lib.mkOption {
        type = lib.types.str;
        description = "GGUF file within the repository, downloaded into `modelDir`.";
        example = "Qwen3.6-35B-A3B-UD-IQ4_XS.gguf";
      };
      revision = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = ''
          Hugging Face commit to download the file from, so a later push to the
          repository cannot change the model. `null` follows `main`.
        '';
        example = "a483e9e6cbd595906af30beda3187c2663a1118c";
      };
      sha256 = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = ''
          Expected SHA-256 of the file (the Hugging Face LFS object id). A
          download that does not match is discarded and retried; a match is
          recorded next to the file so later runs skip re-hashing it.
        '';
      };
      args = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [];
        description = "Extra `llama-server` arguments (context size, KV cache type, sampling).";
      };
      ttl = lib.mkOption {
        type = lib.types.ints.unsigned;
        default = 600;
        description = ''
          Seconds of inactivity before llama-swap stops the server. Stopping the
          process is what returns its wired GPU memory to macOS; 0 never unloads.
        '';
      };
      settings = lib.mkOption {
        type = lib.types.attrsOf lib.types.anything;
        default = {};
        description = "Extra llama-swap model settings merged into the generated entry (aliases, filters).";
      };
    };
  };
in
  {
    options.local.features.llama-swap = {
      enable = lib.mkEnableOption "llama-swap proxy serving local GGUF models through llama-server";

      port = lib.mkOption {
        type = lib.types.port;
        default = 8080;
        description = "Loopback port llama-swap listens on (OpenAI and Anthropic compatible APIs).";
      };

      modelDir = lib.mkOption {
        type = lib.types.str;
        default = "/Users/${config.system.primaryUser}/.local/share/llm/models";
        defaultText = lib.literalExpression ''"/Users/''${config.system.primaryUser}/.local/share/llm/models"'';
        description = "Directory model files are downloaded into; kept outside the Nix store.";
      };

      models = lib.mkOption {
        type = lib.types.attrsOf (lib.types.submodule modelOptions);
        default = {};
        description = "Models keyed by the name clients request.";
      };

      activityStore = lib.mkOption {
        type = lib.types.str;
        default = "/Users/${config.system.primaryUser}/Library/Application Support/llama-swap-activity.db";
        defaultText = lib.literalExpression ''"/Users/''${config.system.primaryUser}/Library/Application Support/llama-swap-activity.db"'';
        description = ''
          SQLite file where llama-swap keeps per-request activity (tokens, speed)
          shown in its web UI at `/ui`, so it survives restarts.
        '';
      };
    };
  }
  // lib.optionalAttrs isDarwin {
    config = lib.mkIf cfg.enable (let
      userHome = "/Users/${config.system.primaryUser}";

      # llama-swap substitutes ${PORT} itself, so it is escaped from Nix.
      mkModel = model:
        {
          cmd = lib.concatStringsSep " " ([
              "${pkgs.llama-cpp}/bin/llama-server"
              "--host"
              "127.0.0.1"
              "--port"
              "\${PORT}"
              "--model"
              "${cfg.modelDir}/${model.file}"
            ]
            ++ model.args);
          inherit (model) ttl;
        }
        // model.settings;

      unvalidatedConfig = (pkgs.formats.yaml {}).generate "llama-swap-unvalidated.yaml" {
        # A cold load of an ~18 GB model from disk outlasts the 120 s default.
        healthCheckTimeout = 600;
        # Loading-status text injected as reasoning confuses agent harnesses.
        sendLoadingState = false;
        # llama-server's own log (cache reuse, checkpoint restores,
        # speculation) alongside the proxy's request lines.
        logToStdout = "both";
        store.path = cfg.activityStore;
        models = lib.mapAttrs (_: mkModel) cfg.models;
      };

      # This llama-swap has no -validate flag, so the config must start a real
      # server, with the activity store moved to the build's temp dir. A
      # config llama-swap rejects then fails the build instead of the
      # launchd agent.
      configFile =
        pkgs.runCommand "llama-swap.yaml" {
          nativeBuildInputs = [pkgs.curl];
          __darwinAllowLocalNetworking = true;
        } ''
          sed "s|${cfg.activityStore}|$TMPDIR/activity.db|" ${unvalidatedConfig} > check.yaml
          port=$((20000 + RANDOM % 20000))
          ${pkgs.llama-swap}/bin/llama-swap -config check.yaml -listen 127.0.0.1:$port > llama-swap.log 2>&1 &
          pid=$!
          for _ in $(seq 100); do
            if curl -sf http://127.0.0.1:$port/v1/models > /dev/null; then
              kill $pid
              cp ${unvalidatedConfig} $out
              exit 0
            fi
            kill -0 $pid 2> /dev/null || break
            sleep 0.2
          done
          kill $pid 2> /dev/null || true
          echo "llama-swap rejected the generated config:" >&2
          cat llama-swap.log >&2
          exit 1
        '';

      fetchModel = model: let
        dest = "${cfg.modelDir}/${model.file}";
        args =
          [model.repo model.file "--local-dir" cfg.modelDir]
          ++ lib.optionals (model.revision != null) ["--revision" model.revision];
      in
        if model.sha256 == null
        then "hf download ${lib.escapeShellArgs args}"
        else ''
          if [ "$(cat ${lib.escapeShellArg "${dest}.sha256"} 2> /dev/null)" != ${model.sha256} ] || [ ! -f ${lib.escapeShellArg dest} ]; then
            hf download ${lib.escapeShellArgs args}
            actual=$(sha256sum ${lib.escapeShellArg dest} | cut -d' ' -f1)
            if [ "$actual" != ${model.sha256} ]; then
              echo "${model.file}: sha256 $actual, expected ${model.sha256}; discarding" >&2
              rm -f ${lib.escapeShellArg dest}
              exit 1
            fi
            echo ${model.sha256} > ${lib.escapeShellArg "${dest}.sha256"}
          fi
        '';

      downloadScript = pkgs.writeShellApplication {
        name = "llama-swap-model-download";
        runtimeInputs = [pkgs.python3Packages.huggingface-hub pkgs.coreutils];
        text = ''
          mkdir -p ${lib.escapeShellArg cfg.modelDir}
          ${lib.concatMapStringsSep "\n" fetchModel (lib.attrValues cfg.models)}
        '';
      };
    in {
      environment.systemPackages = [pkgs.llama-swap pkgs.llama-cpp downloadScript];

      launchd.agents.llama-swap = {
        serviceConfig = {
          ProgramArguments = [
            "${pkgs.llama-swap}/bin/llama-swap"
            "-config"
            "${configFile}"
            "-listen"
            "127.0.0.1:${toString cfg.port}"
          ];
          KeepAlive = true;
          RunAtLoad = true;
          # Not /tmp: the sandboxed opencode web agent can write there, and a
          # symlink planted at the log path would redirect this unsandboxed
          # append into any file the user owns.
          StandardOutPath = "${userHome}/Library/Logs/llama-swap.log";
          StandardErrorPath = "${userHome}/Library/Logs/llama-swap.log";
          EnvironmentVariables.HOME = userHome;
        };
      };

      launchd.agents.llama-swap-model-download = lib.mkIf (cfg.models != {}) {
        serviceConfig = {
          ProgramArguments = ["${downloadScript}/bin/llama-swap-model-download"];
          RunAtLoad = true;
          # Retry an offline or interrupted download; `hf download` resumes.
          KeepAlive.SuccessfulExit = false;
          ThrottleInterval = 300;
          StandardOutPath = "${userHome}/Library/Logs/llama-swap-model-download.log";
          StandardErrorPath = "${userHome}/Library/Logs/llama-swap-model-download.log";
          EnvironmentVariables.HOME = userHome;
        };
      };
    });
  }
  // lib.optionalAttrs isLinux {
    config = lib.mkIf cfg.enable {
      assertions = [
        {
          assertion = false;
          message = "local.features.llama-swap is darwin-only; use services.llama-swap on NixOS.";
        }
      ];
    };
  }
