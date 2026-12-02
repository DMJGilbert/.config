{pkgs, ...}: let
  username = "darren";
  userHome = "/Users/${username}";
  hmApps = "${userHome}/Applications/Home Manager Apps";
  llamaServerArgs = [
    "--flash-attn"
    "on"
    "--cache-type-k"
    "q8_0"
    "--cache-type-v"
    "q8_0"
    "--n-gpu-layers"
    "99"
    "--jinja"
  ];
  # Dense, so roughly a quarter of qwen3.6's speed, traded for stronger
  # instruction following. 16.6 GB weights; one slot. reasoning_effort is a
  # top-level request field that defaults to xhigh.
  qwen38 = {
    repo = "unsloth/Qwen3.8-27B-GGUF";
    file = "Qwen3.8-27B-UD-Q4_K_M.gguf";
    revision = "ce331efc48d5722b4b8041f72793e530eae18d9b";
    sha256 = "1bce504dfecd84153666928a41d8a66706f0158d3a317bc5196b72819d7dc529";
    # Reloading costs a full uncached prefill (~18 min at 60k tokens), so
    # the model stays loaded through a wait on a permission prompt.
    ttl = 3600;
    # The model is hybrid: 48 of its 64 layers are recurrent, so llama.cpp can
    # only resume a changed prompt from a saved checkpoint. Denser checkpoints
    # shorten that re-prefill, and a 10 GB prompt cache holds a full 128k
    # session when another request takes the slot (measured 8.5 GB of saved
    # state, checkpoints included, at 116k tokens).
    args =
      llamaServerArgs
      ++ [
        "--cache-ram"
        "10240"
        "--checkpoint-min-step"
        "2048"
        "--ctx-size"
        "131072"
        "--parallel"
        "1"
      ];
    settings.filters.setParamsByID."\${MODEL_ID}" = {
      reasoning_effort = "medium";
      temperature = 1.0;
      top_p = 0.95;
      top_k = 20;
      min_p = 0.0;
    };
  };
in {
  imports = [./shared.nix];

  # Enable cross-platform services via feature-flag modules
  local.services.tailscale.enable = true;

  # llama-swap keeps one model loaded at a time, each within ~22 GB wired, and
  # stops it after the TTL. Every model gets 128k per slot, so clients cap their
  # context at 131072. Sampling follows each model card.
  local.features.llama-swap = {
    enable = true;
    models = {
      # ~21 GB wired (17.7 GB weights + q8_0 KV for 2x128k). The baseline the
      # other models are trialled against.
      "qwen3.6" = {
        repo = "unsloth/Qwen3.6-35B-A3B-GGUF";
        file = "Qwen3.6-35B-A3B-UD-IQ4_XS.gguf";
        revision = "a483e9e6cbd595906af30beda3187c2663a1118c";
        sha256 = "649d7508507b84638732c4f52c24c8b15843c6dca2f3ff793ae07c14a67ebbb3";
        args =
          llamaServerArgs
          ++ [
            "--cache-ram"
            "2048"
            "--ctx-size"
            "262144"
            "--parallel"
            "2"
            "--temp"
            "0.6"
            "--top-p"
            "0.95"
            "--top-k"
            "20"
          ];
        # The --temp/--top-p/--top-k flags are only defaults that a client's own
        # values replace (Claude Code sends temperature 1), so they are enforced
        # per request here.
        settings.filters.setParamsByID = {
          "\${MODEL_ID}" = {
            chat_template_kwargs.preserve_thinking = true;
            temperature = 0.6;
            top_p = 0.95;
            top_k = 20;
          };
          "\${MODEL_ID}:fast" = {
            chat_template_kwargs.enable_thinking = false;
            temperature = 0.7;
            top_p = 0.8;
            presence_penalty = 1.5;
          };
        };
      };
      "qwen3.8-27b" = qwen38;
      # A/B trial: drafts tokens by matching n-grams already in the context,
      # which suits an agent that re-emits code it has just read.
      "qwen3.8-27b-ngram" = qwen38 // {args = qwen38.args ++ ["--spec-type" "ngram-mod"];};
    };
  };

  security.pam.services.sudo_local.touchIdAuth = true;

  # Fonts managed through nix-darwin
  fonts.packages = with pkgs; [
    nerd-fonts.sauce-code-pro
    nerd-fonts.jetbrains-mono
    nerd-fonts.fira-code
  ];

  system = {
    primaryUser = username;
    stateVersion = 5;
    keyboard = {
      enableKeyMapping = true;
      # use caps lock as ctrl instead of YELLING
      remapCapsLockToControl = true;
    };
    defaults = {
      loginwindow = {
        GuestEnabled = false;
        DisableConsoleAccess = true;
      };
      finder = {
        AppleShowAllExtensions = true;
        FXEnableExtensionChangeWarning = false;
        _FXShowPosixPathInTitle = true;
        ShowStatusBar = true;
        ShowPathbar = true;
        _FXSortFoldersFirst = true;
        FXDefaultSearchScope = "SCcf";
        FXPreferredViewStyle = "clmv";
        NewWindowTarget = "Home";
        QuitMenuItem = true;
        FXRemoveOldTrashItems = true;
        _FXEnableColumnAutoSizing = true;
      };
      menuExtraClock = {
        ShowSeconds = true;
        Show24Hour = true;
        ShowAMPM = false;
        ShowDate = 1;
        ShowDayOfWeek = true;
      };
      dock = {
        # auto show and hide dock
        autohide = true;
        # remove delay for showing dock
        autohide-delay = 0.0;
        # how fast is the dock showing animation
        autohide-time-modifier = 1.0;
        # set the icon size of all dock items
        tilesize = 30;
        static-only = false;
        # show hidden applications as translucent
        showhidden = true;
        show-recents = false;
        show-process-indicators = true;
        orientation = "bottom";
        # don't automatically rearrange spaces based on the most recent one
        mru-spaces = false;
        launchanim = false;
        mineffect = "scale";
        minimize-to-application = true;
        expose-animation-duration = 0.1;
        wvous-bl-corner = 1;
        wvous-br-corner = 1;
        wvous-tl-corner = 1;
        wvous-tr-corner = 1;
        persistent-apps = [
          "/System/Applications/Apps.app"
          {spacer = {small = false;};}
          "/System/Cryptexes/App/System/Applications/Safari.app"
          # Home Manager's app copies keep one path across upgrades; a store
          # path would register a new bundle with LaunchServices each version.
          "${hmApps}/WezTerm.app"
          "/System/Applications/Mail.app"
          "/Applications/Microsoft Teams.app"
          "${hmApps}/Slack.app"
          "${hmApps}/Obsidian.app"
          "/Applications/Home Assistant.app"
          "/System/Applications/Music.app"
          {spacer = {small = false;};}
        ];
      };
      spaces.spans-displays = false;
      NSGlobalDomain = {
        _HIHideMenuBar = true;

        "com.apple.sound.beep.feedback" = 0;
        "com.apple.sound.beep.volume" = 0.0;

        # expand the save panel by default
        NSNavPanelExpandedStateForSaveMode = true;
        NSNavPanelExpandedStateForSaveMode2 = true;

        # Disable automatic typography options I find annoying while typing code
        NSAutomaticCapitalizationEnabled = false;
        NSAutomaticDashSubstitutionEnabled = false;
        NSAutomaticPeriodSubstitutionEnabled = false;
        NSAutomaticQuoteSubstitutionEnabled = false;

        # enable tap-to-click (mode 1)
        "com.apple.mouse.tapBehavior" = 1;

        # Enable full keyboard access for all controls
        # (e.g. enable Tab in modal dialogs)
        AppleKeyboardUIMode = 3;

        # Disable press-and-hold for keys in favor of key repeat
        ApplePressAndHoldEnabled = false;

        # Set a very fast keyboard repeat rate
        KeyRepeat = 3;
        InitialKeyRepeat = 15;

        # Enable subpixel font rendering on non-Apple LCDs
        # Reference: https://github.com/kevinSuttle/macOS-Defaults/issues/17#issuecomment-266633501
        AppleFontSmoothing = 2;

        # Finder: show all filename extensions
        AppleShowAllExtensions = true;
        AppleShowScrollBars = "Automatic";

        NSAutomaticSpellingCorrectionEnabled = false;
        NSAutomaticInlinePredictionEnabled = false;
        NSDocumentSaveNewDocumentsToCloud = false;
        AppleInterfaceStyle = "Dark";
        AppleICUForce24HourTime = true;
        NSWindowShouldDragOnGesture = true;
        AppleSpacesSwitchOnActivate = false;
        NSStatusItemSpacing = 6;
        NSStatusItemSelectionPadding = 6;
        AppleMeasurementUnits = "Centimeters";
        AppleMetricUnits = 1;
        AppleTemperatureUnit = "Celsius";
      };

      CustomUserPreferences = {
        "com.apple.trackpad" = {"scaling" = 2;};
        "com.apple.mouse" = {"scaling" = 2.5;};
        "com.apple.desktopservices" = {"DSDontWriteNetworkStores" = false;};
        "com.apple.finder" = {
          "ShowExternalHardDrivesOnDesktop" = false;
          "ShowRemovableMediaOnDesktop" = false;
          "WarnOnEmptyTrash" = false;
        };
        "NSGlobalDomain" = {
          "NSTableViewDefaultSizeMode" = 1;
          "WebKitDeveloperExtras" = true;
          "NSAutomaticWindowAnimationsEnabled" = false;
          "NSDisableAutomaticTermination" = true;
          "NSWindowResizeTime" = 0.001;
          "NSUseAnimatedFocusRing" = false;
        };
        "com.apple.ImageCapture" = {"disableHotPlug" = true;};
        "com.apple.Safari" = {
          "IncludeInternalDebugMenu" = true;
          "IncludeDevelopMenu" = true;
          "WebKitDeveloperExtrasEnabledPreferenceKey" = true;
          "AutoOpenSafeDownloads" = false;
          "ShowFullURLInSmartSearchField" = true;
          "UniversalSearchEnabled" = false;
          "SuppressSearchSuggestions" = true;
          "FindOnPageMatchesWordStartsOnly" = false;
          "com.apple.Safari.ContentPageGroupIdentifier.WebKit2DeveloperExtrasEnabled" =
            true;
        };
        "com.apple.AdLib" = {
          "allowApplePersonalizedAdvertising" = false;
          "forceLimitAdTracking" = true;
        };
        "com.apple.Siri" = {
          "StatusMenuVisible" = false;
          "UserHasDeclinedEnable" = true;
        };
      };

      # Save screenshots to Downloads folder
      screencapture.location = "${userHome}/Downloads";
      LaunchServices = {
        # Disable the "Are you sure you want to open this application?" dialog
        LSQuarantine = false;
      };
      screensaver = {
        askForPassword = true;
        askForPasswordDelay = 0;
      };
      controlcenter.BatteryShowPercentage = true;
      WindowManager.StandardHideDesktopIcons = true;
      trackpad.TrackpadThreeFingerDrag = true;
      SoftwareUpdate.AutomaticallyInstallMacOSUpdates = false;
      universalaccess = {
        reduceMotion = true;
        reduceTransparency = true;
        closeViewScrollWheelToggle = true;
      };
      ActivityMonitor.IconType = 5;
    };
    startup.chime = false;
  };

  networking.applicationFirewall = {
    enable = true;
    allowSigned = true;
    allowSignedApp = true;
    enableStealthMode = true;
  };
}
