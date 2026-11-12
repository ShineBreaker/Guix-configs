{ pkgs, inputs, ... }:

{
  imports = [
    ./code.nix
    ./llm-agents.nix
  ];

  home.packages =
    (with pkgs; [
      ## Tools
      localsend

      ## Editor
      apostrophe

      ## Graphics
      inputs.graphite.packages.${pkgs.stdenv.hostPlatform.system}.default

      ## Android
      pmbootstrap

      ## Gaming Tools
      gamescope
      mangojuice
      winetricks

      ## Environment management
      biome
      bun
      pnpm

      ## LSP
      bash-language-server
      kotlin-language-server
      nil
      package-version-server
      typescript-language-server
      vscode-langservers-extracted

      # Communication
      discord
      feishu-cli
      telegram-desktop
      wechat
      wemeet

      (feishu.override {
        commandLineArgs = "--ozone-platform=wayland --enable-features=UseOzonePlatform,WaylandWindowDecorations --enable-wayland-ime --wayland-text-input-version=3";
      })

      (qq.override {
        commandLineArgs = "--ozone-platform=wayland --enable-features=UseOzonePlatform,WaylandWindowDecorations --enable-wayland-ime --wayland-text-input-version=3";
      })
    ])
    ++ (with pkgs.jetbrains; [
      idea
      pycharm
    ]);
}
