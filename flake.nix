{
  description = "DMJGilbert Home Manager & NixOS configurations";
  nixConfig = {
    extra-substituters = [
      "https://iofq.cachix.org"
    ];
    extra-trusted-public-keys = [
      "iofq.cachix.org-1:54GHlWCnp/MZ+kXBcXMhfF1aoMJsyAMBvUlqEMXLuOE="
    ];
  };
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    hardware = {
      url = "github:NixOS/nixos-hardware";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    darwin = {
      url = "github:nix-darwin/nix-darwin";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    pre-commit-hooks = {
      url = "github:cachix/pre-commit-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    impermanence = {
      url = "github:nix-community/impermanence";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };
    # AI coding tools packaged daily, ahead of nixpkgs; only opencode is used.
    llm-agents = {
      url = "github:numtide/llm-agents.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };
  outputs = {
    darwin,
    hardware,
    nixpkgs,
    home-manager,
    sops-nix,
    treefmt-nix,
    pre-commit-hooks,
    disko,
    impermanence,
    ...
  } @ inputs: let
    mkDarwin = import ./lib/mkdarwin.nix;
    mkNixos = import ./lib/mknixos.nix;
    mkHome = import ./lib/mkhome.nix;
    # Overlays is the list of overlays we want to apply from flake inputs.
    overlays = [
      (import ./overlays/pkgs.nix)
      inputs.llm-agents.overlays.shared-nixpkgs
    ];
    # Systems to generate devShells and checks for
    forAllSystems = nixpkgs.lib.genAttrs ["aarch64-darwin" "x86_64-linux"];
    # Standalone Home Manager configs — defined here so checks can reference them.
    homeConfigurations = {
      ryukyu = mkHome {
        inherit nixpkgs home-manager overlays;
        system = "aarch64-darwin";
        user = "darren";
        homeDirectory = "/Users/darren";
      };
      rubecula = mkHome {
        inherit nixpkgs home-manager overlays;
        system = "x86_64-linux";
        user = "darren";
        homeDirectory = "/home/darren";
      };
    };

    # treefmt configuration shared across all systems
    treefmtIncludes = import ./lib/treefmt-includes.nix;
    treefmtEval = forAllSystems (system:
      treefmt-nix.lib.evalModule nixpkgs.legacyPackages.${system} {
        projectRootFile = "flake.nix";
        # sops writes these files itself (4-space YAML); a formatter rewriting
        # them makes every `sops set` and every commit undo each other.
        settings.global.excludes = ["secrets/*"];
        programs = {
          alejandra.enable = true;
          stylua.enable = true;
          prettier = {
            enable = true;
            includes = treefmtIncludes.prettier;
          };
          rustfmt.enable = true;
          ruff-format.enable = true;
          ruff-check.enable = true;
        };
      });

    # pre-commit hooks configuration shared across all systems
    preCommitChecks = forAllSystems (system: let
      pkgs = nixpkgs.legacyPackages.${system};
      # secrets/claude.yaml.template documents a workflow that writes plaintext
      # into secrets/*.yaml before `sops -e -i` encrypts it. A commit inside
      # that window would publish real tokens, so refuse any secrets/*.yaml
      # that lacks a sops metadata block. The .template files are plaintext by
      # design and don't match (they end in .template, not .yaml).
      checkSopsEncrypted = pkgs.writeShellScript "check-sops-encrypted" ''
        status=0
        for f in "$@"; do
          if ! grep -q '^sops:' "$f"; then
            echo "ERROR: $f is not sops-encrypted — run: sops -e -i $f" >&2
            status=1
          fi
        done
        exit $status
      '';
    in
      pre-commit-hooks.lib.${system}.run {
        src = ./.;
        hooks = {
          treefmt = {
            enable = true;
            package = treefmtEval.${system}.config.build.wrapper;
          };
          statix.enable = true;
          deadnix.enable = true;
          # Scans staged files for credential-shaped strings.
          ripsecrets.enable = true;
          sops-encrypted = {
            enable = true;
            name = "sops-encrypted";
            description = "Refuse unencrypted secrets/*.yaml";
            entry = "${checkSopsEncrypted}";
            files = "^secrets/.*\\.yaml$";
            language = "system";
          };
          # shellcheck fires per-staged-file, so legacy scripts only get
          # caught when next edited (progressive improvement).
          shellcheck.enable = true;
          yamllint = {
            enable = true;
            # secrets/ contains sops-encrypted YAML with long ciphertext lines
            excludes = ["^secrets/"];
            # The hook runs yamllint with --strict, so warnings are fatal.
            # yamllint does not auto-discover a config here, so pass it.
            settings.configPath = ".yamllint.yaml";
          };
        };
      });
  in {
    # Expose treefmt wrapper as the flake formatter (used by `nix fmt`)
    formatter = forAllSystems (system: treefmtEval.${system}.config.build.wrapper);

    # Development shell for working on this config
    devShells = forAllSystems (system: let
      pkgs = nixpkgs.legacyPackages.${system};
    in {
      default = pkgs.mkShell {
        packages =
          (with pkgs; [
            nil # Nix LSP
            markdownlint-cli2 # Markdown linter
            yamllint # YAML linter
          ])
          ++ [treefmtEval.${system}.config.build.wrapper]
          ++ preCommitChecks.${system}.enabledPackages;
        shellHook = ''
          ${preCommitChecks.${system}.shellHook}
        '';
      };
    });

    # Flake checks for CI
    checks = forAllSystems (system: let
      pkgs = nixpkgs.legacyPackages.${system};
    in
      {
        formatting = treefmtEval.${system}.config.build.check inputs.self;
        pre-commit = preCommitChecks.${system};
        markdown = pkgs.runCommand "check-markdown" {} ''
          ${pkgs.findutils}/bin/find ${inputs.self} -name '*.md' -type f \
            -not -path '*/.git/*' -print0 | \
            ${pkgs.findutils}/bin/xargs -0 \
            ${pkgs.markdownlint-cli2}/bin/markdownlint-cli2 \
            --config ${./.markdownlint-cli2.yaml} \
            2>&1 || {
            echo ""
            echo "Fix markdown issues with: markdownlint-cli2 --fix '**/*.md'"
            exit 1
          }
          touch $out
        '';
        # Cross-system evaluation smoke checks. These reference
        # `.activationPackage.drvPath` (a string), forcing the home-manager
        # module tree to fully evaluate without building any platform-specific
        # binaries. Catches eval errors (missing options, type mismatches,
        # broken assertions) before the change reaches the matching runner.
        home-darren-ryukyu-eval = pkgs.runCommand "home-darren-ryukyu-eval" {
          drvPath = builtins.unsafeDiscardStringContext homeConfigurations.ryukyu.activationPackage.drvPath;
        } "echo ryukyu drv: $drvPath > $out";

        home-darren-rubecula-eval = pkgs.runCommand "home-darren-rubecula-eval" {
          drvPath = builtins.unsafeDiscardStringContext homeConfigurations.rubecula.activationPackage.drvPath;
        } "echo rubecula drv: $drvPath > $out";

        # The same eval-only trick for the OS-level closures. Without these,
        # `nix flake check` gates only home-manager: darwinConfigurations isn't
        # a standard flake output so it is skipped entirely, and
        # nixosConfigurations is evaluated but never forced. That left the whole
        # machines/ and modules/services/ tree with no CI gate.
        darwin-ryukyu-eval = pkgs.runCommand "darwin-ryukyu-eval" {
          drvPath = builtins.unsafeDiscardStringContext inputs.self.darwinConfigurations.ryukyu.system.drvPath;
        } "echo ryukyu system drv: $drvPath > $out";

        nixos-rubecula-eval = pkgs.runCommand "nixos-rubecula-eval" {
          drvPath = builtins.unsafeDiscardStringContext inputs.self.nixosConfigurations.rubecula.config.system.build.toplevel.drvPath;
        } "echo rubecula system drv: $drvPath > $out";

        # The eval checks never build the Home Assistant floorplan, which is
        # rendered by a Python script at build time and runs nowhere else.
        # Build it on every system and run its tests, which also check each
        # dashboard card's rules against the drawings.
        hass-floorplan =
          (import ./modules/services/home-assistant/dashboard/floorplan {
            inherit pkgs;
            inherit (pkgs) lib;
            rooms = import ./modules/services/home-assistant/dashboard/rooms.nix;
          }).tests;
      }
      # Full activation-package build only on the matching runner — the
      # derivation contains platform-native binaries that can't cross-build.
      // pkgs.lib.optionalAttrs (system == "aarch64-darwin") {
        home-darren-ryukyu = homeConfigurations.ryukyu.activationPackage;

        # The eval checks never load the files the local LLM services read at
        # runtime. The llama-swap module already test-starts its config; this
        # check starts it again, with the activity store moved to the build's
        # temp dir, and requires it to serve every model opencode offers. The
        # opencode web Seatbelt profile is not covered: macOS refuses to apply
        # a profile inside a Nix build, and sandbox-exec cannot compile one
        # without applying it.
        local-llm-config = let
          darwin = inputs.self.darwinConfigurations.ryukyu.config;
          hm = darwin.home-manager.users.darren;
          llamaSwapArgs = darwin.launchd.agents.llama-swap.serviceConfig.ProgramArguments;
          opencodeJson = hm.xdg.configFile."opencode/opencode.json".source;
          # /v1/models lists only model names, not the setParamsByID aliases.
          aliases = pkgs.lib.concatLists (pkgs.lib.mapAttrsToList (name: model:
            map (builtins.replaceStrings ["\${MODEL_ID}"] [name])
            (builtins.attrNames (model.settings.filters.setParamsByID or {})))
          darwin.local.features.llama-swap.models);
        in
          pkgs.runCommand "local-llm-config" {nativeBuildInputs = [pkgs.curl pkgs.jq];} ''
            sed "s|${darwin.local.features.llama-swap.activityStore}|$TMPDIR/activity.db|" \
              ${builtins.elemAt llamaSwapArgs 2} > config.yaml
            ${builtins.elemAt llamaSwapArgs 0} -config config.yaml -listen 127.0.0.1:18080 &
            trap 'kill $!' EXIT
            for _ in $(seq 50); do
              curl -sf http://127.0.0.1:18080/v1/models > models.json && break
              sleep 0.2
            done
            jq --argjson aliases '${builtins.toJSON aliases}' \
              '.data += ($aliases | map({id: .}))' models.json > served.json
            mv served.json models.json
            for model in $(jq -r '.provider."llama-swap".models | keys[]' ${opencodeJson}); do
              jq -e --arg m "$model" 'any(.data[]; .id == $m)' models.json > /dev/null \
                || { echo "llama-swap does not serve opencode model $model" >&2; exit 1; }
            done
            touch $out
          '';
      }
      // pkgs.lib.optionalAttrs (system == "x86_64-linux") {
        home-darren-rubecula = homeConfigurations.rubecula.activationPackage;
      });

    darwinConfigurations.ryukyu = mkDarwin "ryukyu" {
      inherit darwin nixpkgs home-manager overlays sops-nix;
      system = "aarch64-darwin";
      user = "darren";
      homeManagerUser = ./users/darren/home-manager.nix;
      extraUserModules = [
        ./users/darren/darwin-user.nix
        ./users/darren/darwin-homebrew.nix
        ./users/darren/sops.nix
      ];
    };
    nixosConfigurations.rubecula = mkNixos "rubecula" {
      inherit hardware nixpkgs home-manager overlays sops-nix;
      system = "x86_64-linux";
      user = "darren";
      homeManagerUser = ./users/darren/home-manager.nix;
      extraUserModules = [
        ./users/darren/nixos.nix
        ./users/darren/sops.nix
      ];
      extraModules = [
        hardware.nixosModules.common-cpu-amd
        hardware.nixosModules.common-gpu-amd
        impermanence.nixosModules.impermanence
      ];
    };

    # Fresh-install variant for nixos-anywhere — applies the disko btrfs layout
    # at install time, overriding the ext4 mkDefault mounts in hardware/rubecula.nix.
    # Run: nix run github:nix-community/nixos-anywhere -- --flake .#rubecula-install root@<ip>
    # After a successful reinstall, fold disko into .#rubecula and remove this output.
    nixosConfigurations.rubecula-install = mkNixos "rubecula" {
      inherit hardware nixpkgs home-manager overlays sops-nix;
      system = "x86_64-linux";
      user = "darren";
      homeManagerUser = ./users/darren/home-manager.nix;
      extraUserModules = [
        ./users/darren/nixos.nix
        ./users/darren/sops.nix
      ];
      extraModules = [
        hardware.nixosModules.common-cpu-amd
        hardware.nixosModules.common-gpu-amd
        impermanence.nixosModules.impermanence
        disko.nixosModules.disko
        ./disko/rubecula.nix
      ];
    };

    inherit homeConfigurations;
  };
}
