{
  lib,
  modulesPath,
  ...
}:

let
  # A path here copies only the secrets file, while one through inputs.self would put the whole repo on a public machine
  secrets = ../../../secrets/suzuka;
in
{
  imports = [ (modulesPath + "/profiles/minimal.nix") ];

  ##################
  # Custom modules #
  ##################

  server = {
    ip = null;
    domain = null;
  };

  secrets.directory = secrets;

  ssh = {
    enable = true;
    disableAssertion = true;
  };

  edge-forward = {
    enable = true;

    peerPublicKey = "pa+zceUqHhM1l7Lue0aPqh+qba/CX94lI4M+qz4PKGs=";
  };

  ##################
  # Configurations #
  ##################

  # Only root logs in, since this machine is only ever deployed to from another one
  users.users.root.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFZ6rqJxjy/EIKRvf43R1KwhL4cEZs6fXuGEQmecBT3p ashe@tomoe"
  ];

  # Leave out the repo and nixpkgs, which nothing here evaluates
  nix.config.enable = false;
  nixpkgs.flake = {
    setNixPath = false;
    setFlakeRegistry = false;
  };
  programs = {
    git.enable = false;
    nh.enable = false;
  };

  # Old systems would fill the small disk, but recent ones stay in the boot menu as the way back in
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };

  system.stateVersion = "27.05";
}
