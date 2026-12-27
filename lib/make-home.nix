{ self, ... }@inputs:
user: host: system:

let
  config-file = import "${self}/home/configurations/${user}@${host}.nix";
  isDarwin = inputs.nixpkgs.lib.hasSuffix "darwin" system;
  home-directory = if isDarwin then "/Users/${user}" else "/home/${user}";
  machines = import ./machines.nix inputs;

in
inputs.home-manager.lib.homeManagerConfiguration {
  pkgs = inputs.nixpkgs.legacyPackages.${system};
  extraSpecialArgs = {
    inherit inputs;
    inherit (machines) hosts homes;

    # The NixOS machine this home is on, or null when it runs something else
    host = machines.hosts.${host} or null;
    shared-lib = import ./shared;
  };
  modules = self.homeModules ++ [
    config-file
    inputs.multiverse.homeManagerModules.default
    inputs.nur.modules.homeManager.default
    {
      home = {
        username = user;
        homeDirectory = home-directory;
        stateVersion = "26.05";
      };
      nix = {
        package =
          if self.nixosConfigurations ? ${host} then
            inputs.nixpkgs.legacyPackages.${system}.lixPackageSets.stable.lix
          else
            inputs.nixpkgs.legacyPackages.${system}.nix;
        settings.experimental-features = [
          "nix-command"
          "flakes"
        ];
      };
      programs = {
        home-manager.enable = true;
        git.enable = inputs.nixpkgs.lib.mkDefault true;
        jujutsu.enable = inputs.nixpkgs.lib.mkDefault true;
        nh.enable = inputs.nixpkgs.lib.mkDefault true;
        nix-your-shell.enable = inputs.nixpkgs.lib.mkDefault true;
      };
    }
  ];
}
