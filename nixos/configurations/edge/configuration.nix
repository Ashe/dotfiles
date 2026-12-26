{
  lib,
  modulesPath,
  ...
}:

let
  # A path here copies only this folder, while one through inputs.self would put the whole repo on a public machine
  secrets = ../../../secrets/edge;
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

  # Fill in: secrets/edge is made once the installed machine's SSH host key is known
  secrets.directory = lib.mkIf (builtins.pathExists (secrets + "/secrets.yaml")) secrets;

  ssh = {
    enable = true;
    disableAssertion = true;
  };

  edge-forward = {
    enable = true;

    # Fill in: the public half of edge-tunnel-private-key in lab's secrets
    peerPublicKey = null;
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
