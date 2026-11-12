{
  description = "self-using configuration.";

  inputs = {
    nixpkgs.url = "nixpkgs/nixos-unstable";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs = {
        nixpkgs.follows = "nixpkgs";
      };
    };

    llm-agents = {
      url = "github:numtide/llm-agents.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Graphite 矢量绘图，跟随上游 master（nixpkgs 版本滞后且需本地构建）
    graphite.url = "github:GraphiteEditor/Graphite";
  };

  outputs =
    { self, nixpkgs, ... }@inputs:

    (
      let
        system = "x86_64-linux";
        username = "brokenshine";
      in
      {
        homeConfigurations.Guix = inputs.home-manager.lib.homeManagerConfiguration {
          pkgs = nixpkgs.legacyPackages.${system};

          modules = [
            ./configuration/00-main/home.nix

            (
              { pkgs, ... }:
              {
                nixpkgs.overlays = [
                  inputs.llm-agents.overlays.shared-nixpkgs
                ];
              }
            )
          ];

          extraSpecialArgs = { inherit inputs username; };
        };

        # Aliases for home-manager compatibility
        homeConfigurations."${username}" = self.homeConfigurations.Guix;
        homeConfigurations."${username}@localhost" = self.homeConfigurations.Guix;
        homeConfigurations."${username}@$(hostname -s)" = self.homeConfigurations.Guix;
      }
    );
}
