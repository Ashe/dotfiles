{
  config,
  hosts,
  lib,
  pkgs,
  ...
}:

{

  ##################
  # Custom modules #
  ##################

  server = {
    ip = "192.168.1.120";
    router = "192.168.1.1";
  };

  dropbox.enable = true;
  luciole.enable = true;
  noctalia.enable = true;
  steam.enable = true;
  tailscale = {
    enable = true;
    localDomains = lib.mkIf hosts.lab.adguard.enable {
      ${hosts.lab.server.domain} = [ hosts.lab.server.ip ];
    };
  };

  # Review the dotfiles' pull requests on lab's Forgejo through T3 Code
  mira = {
    enable = true;
    user = "ashe";
    forgejo.url = lib.mkIf (
      hosts.lab.forgejo.enable != null
    ) hosts.lab.services.forgejo.settings.server.ROOT_URL;
    allowedSources = lib.optional (hosts.lab.forgejo.enable != null) hosts.lab.server.ip;

    # Sonnet reviews, Haiku is enough for indexing, and the other Claude models step in on usage limits
    settings.llm = {
      model = "claudeAgent::claude-sonnet-5-5";
      routing.indexing = {
        provider = "claudeAgent";
        model = "claude-haiku-5-5";
        reasoning_effort = "low";
      };
      fallback.targets = [
        "claudeAgent::claude-opus-5-5"
        "claudeAgent::claude-haiku-5-5"
      ];
    };

    # Approve and merge clean 5/5 reviews of ashe's own PRs, since there's no CI to gate anyone else's
    settings.auto_merge = {
      enabled = true;
      platforms = [ "forgejo" ];
      repos = [ "forgejo:ashe/dotfiles" ];
      allowed_authors = [ "forgejo:ashe" ];
      approve = true;
      merge = true;
      require_ci_success = false;
    };
  };

  ##################
  # Configurations #
  ##################

  # Bootloader
  boot.loader = {
    systemd-boot.enable = true;
    efi.canTouchEfiVariables = true;
  };

  # Configure networking
  networking = {
    hostName = "tomoe";
    networkmanager.enable = true;
  };

  # The USB hub's network card answers for eno1's address, which NetworkManager takes for a conflict and drops the LAN route
  # Waiting: 2027-07-01, then drop this if https://gitlab.freedesktop.org/NetworkManager/NetworkManager/-/issues/1702 is fixed
  boot.kernel.sysctl."net.ipv4.conf.all.arp_ignore" = 1;

  # Look up everything else through lab for its ad blocking, or the router when lab is down
  services.resolved.settings.Resolve = {
    DNS = lib.optional hosts.lab.adguard.enable hosts.lab.server.ip ++ [ config.server.router ];
    Domains = [ "~." ];
  };

  # Use Tailscale to connect out to other machines, without letting them connect in
  services.tailscale.extraSetFlags = [ "--shields-up" ];

  # Let devices on lab's tailnet reach T3 Code, since their traffic arrives from lab's address
  networking.firewall.extraCommands = lib.mkIf hosts.lab.tailscale.subnetRouter ''
    iptables -I nixos-fw -p tcp -s ${hosts.lab.server.ip} --dport ${toString config.server.defaultPorts.t3code} -j nixos-fw-accept
  '';

  # Trust lab's Caddy root CA so its .lab sites work over HTTPS
  security.pki.certificateFiles = lib.optional (
    hosts.lab.caddy.enable && hosts.lab.caddy.caCertificate != null
  ) hosts.lab.caddy.caCertificate;

  # Enable GPU
  hardware.graphics = {
    enable = true;
    enable32Bit = true;
  };

  # Let PipeWire run audio threads with realtime priority
  security.rtkit.enable = true;

  # The Scarlett sits on a shared USB hub and drives the whole audio graph
  # Pro Audio only advances on the device's interrupts, so one lost interrupt freezes every audio client
  # Use PipeWire's own timer and a safety buffer so a hub hiccup glitches instead of hanging
  services.pipewire.wireplumber.extraConfig."51-scarlett" = {
    "monitor.alsa.rules" = [
      {
        matches = [ { "node.name" = "~alsa_(input|output)\\.usb-Focusrite_Scarlett_.*"; } ];
        actions.update-props = {
          "api.alsa.disable-tsched" = false;
          "api.alsa.headroom" = 1024;
          "session.suspend-timeout-seconds" = 0;
        };
      }
    ];
  };

  # Define a user account. Don't forget to set a password with ‘passwd’.
  users = {
    defaultUserShell = pkgs.bash;
    users.ashe = {
      isNormalUser = true;
      extraGroups = [
        "gamemode"
        "networkmanager"
        "wheel"
      ];
    };
  };

  # Allow unfree packages
  nixpkgs.config.allowUnfree = true;

  # Install system-wide packages
  environment.systemPackages = with pkgs; [
    jujutsu
  ];

  # Enable password management
  services.oo7.enable = true;

  # Let oo7 ask for the keyring password when it differs from the login one
  services.dbus.packages = [ pkgs.gcr_3 ];

  # Kill processes when running out of RAM
  services.earlyoom = {
    enable = true;
    freeMemThreshold = 5;
    freeSwapThreshold = 10;
    enableNotifications = true;
  };

  # Ensure zsh is available to users
  programs.zsh.enable = true;

  # Enable flatpak package manager
  services.flatpak.enable = true;

  # CPU frequency scaling (closest to ondemand that amd_pstate can do)
  powerManagement.cpuFreqGovernor = "powersave";
  systemd.tmpfiles.rules = [
    "w /sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference - - - - balance_power"
  ];

  # Set time zone
  time.timeZone = "Europe/London";

  # Configure internationalisation properties
  i18n = {
    defaultLocale = "en_GB.UTF-8";
    extraLocaleSettings = {
      LC_ADDRESS = "en_GB.UTF-8";
      LC_IDENTIFICATION = "en_GB.UTF-8";
      LC_MEASUREMENT = "en_GB.UTF-8";
      LC_MONETARY = "en_GB.UTF-8";
      LC_NAME = "en_GB.UTF-8";
      LC_NUMERIC = "en_GB.UTF-8";
      LC_PAPER = "en_GB.UTF-8";
      LC_TELEPHONE = "en_GB.UTF-8";
      LC_TIME = "en_GB.UTF-8";
    };
  };

  # Configure keymap in X11
  services.xserver.xkb = {
    layout = "us";
    variant = "";
  };

  system.stateVersion = "26.05";
}
