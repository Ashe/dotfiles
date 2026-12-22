{
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    multiverse.url = "github:fzakaria/nixpkgs-multiverse";
    nur.url = "github:nix-community/NUR";
    nixgl.url = "github:nix-community/nixGL";
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    flyline = {
      url = "github:HalFrgrd/flyline";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    hytale-launcher = {
      url = "github:JPyke3/hytale-launcher-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    tangled = {
      url = "git+https://tangled.org/tangled.org/core";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake";
      inputs.home-manager.follows = "home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    hyperline = {
      url = "github:paralin/hyperline-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    llm-agents.url = "github:numtide/llm-agents.nix";
    ladybird = {
      url = "github:LadybirdBrowser/ladybird";
      flake = false;
    };
    mira-t3 = {
      url = "github:luvcie/mira-t3";
      flake = false;
    };

    # Skills for any project and any agent, which the agents module installs
    ai = {
      url = "git+https://forge.lab/ashe/ai";
      flake = false;
    };

    # Fluxer canary's update manifest, which names the current AppImage and its hash
    fluxer-canary = {
      url = "file+https://pkgs.fluxer.com/desktop/canary/linux/x64/latest.json";
      flake = false;
    };

    # Noctalia desktop: no nixpkgs follows so store paths match the binary caches,
    # and the shell and compositor track the 'cachix' branch, which only points at cached commits
    noctalia.url = "github:noctalia-dev/noctalia/cachix";
    umbriel.url = "github:noctalia-dev/umbriel/cachix";
    noctalia-greeter.url = "github:noctalia-dev/noctalia-greeter";
  };
  outputs = inputs: {

    # System configurations and modules
    nixosConfigurations = import ./nixos/configurations inputs;
    nixosModules = import ./nixos/modules;

    # Home-manager configurations and modules
    homeConfigurations = import ./home/configurations inputs;
    homeModules = import ./home/modules;

    # Custom library functions
    lib = import ./lib inputs;

    # Packages to build
    packages = import ./packages inputs;
  };
}
