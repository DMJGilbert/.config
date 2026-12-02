_: {
  homebrew = {
    enable = true;
    onActivation = {
      autoUpdate = true;
      cleanup = "zap";
      extraFlags = ["--force-cleanup"];
    };
    global.brewfile = true;
    brews = [
      "xcode-build-server" # sourcekit-lsp outside of xcode
    ];
    casks = [
      "clickup"
      "displaylink"
      "docker-desktop"
      "figma"
      "swiftformat-for-xcode"
      "microsoft-teams"
      "teamviewer"
      "qmk-toolbox"
      "vlc"
    ];
  };
}
