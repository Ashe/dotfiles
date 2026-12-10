{
  inputs,
  config,
  lib,
  pkgs,
  ...
}:

{
  imports = [
    inputs.noctalia.nixosModules.default
    inputs.umbriel.nixosModules.default
    inputs.noctalia-greeter.nixosModules.default
  ];

  options.noctalia.enable = lib.mkEnableOption "noctalia";

  config = lib.mkIf config.noctalia.enable {

    # Pre-built binaries for the shell, greeter, compositor and portal
    nix.settings = {
      substituters = [
        "https://noctalia.cachix.org"
        "https://umbriel.cachix.org"
      ];
      trusted-public-keys = [
        "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
        "umbriel.cachix.org-1:JfNq/2yg2S6D6z4Z2dVSZrZlDPQTKtexB6GAVLD98nw="
      ];
    };

    programs = {

      # Enable the Umbriel compositor and its screen-sharing portal
      umbriel.enable = true;

      # Enable the Noctalia shell
      noctalia = {
        enable = true;

        # The Wallhaven plugin needs ImageMagick to finish its previews, so put it on the shell's PATH rather than everyone's
        package =
          let
            noctalia = inputs.noctalia.packages.${pkgs.stdenv.hostPlatform.system}.default;
          in
          pkgs.symlinkJoin {
            name = "${noctalia.name}-wrapped";
            paths = [ noctalia ];
            nativeBuildInputs = [ pkgs.makeWrapper ];
            postBuild = ''
              wrapProgram $out/bin/noctalia --suffix PATH : ${lib.makeBinPath [ pkgs.imagemagick ]}
            '';
            inherit (noctalia) meta;
          };

        # Only autostart inside Umbriel so other desktops are unaffected
        systemd = {
          enable = true;
          target = "umbriel-session.target";
        };

        # NetworkManager, Bluetooth, UPower and power profiles for the shell's widgets
        recommendedServices.enable = true;
      };
    };

    # NOTE: Required as of noctalia-dev/noctalia#5318 due to bug upstream.
    # Noctalia won't start otherwise.
    systemd.user.services.noctalia.before = lib.mkForce [ ];

    # Keep the shell and portal running through switches like the compositor, since restarting them crashes T3 Code
    systemd.user.services = {
      noctalia.restartIfChanged = false;
      xdg-desktop-portal-umbriel = {
        restartIfChanged = false;
        enableDefaultPath = false;
      };
    };

    # Enable the Noctalia login manager
    services.displayManager.noctalia-greeter = {
      enable = true;
      passwordless-sync-users = lib.mkDefault (
        lib.attrNames (lib.filterAttrs (_: user: user.isNormalUser) config.users.users)
      );
    };
  };
}
