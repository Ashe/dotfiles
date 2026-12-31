{
  adguard = {
    web = 3000;
    dns = 53;
  };
  affine = {
    web = 3010;
    redis = 6379;
  };
  changedetection = 5005;
  cockpit = 9090;
  cookCli = 9080;
  forgejo = 3030;
  homepage = 3020;
  kavita = 5000;
  mira = 8000;
  ntfy = 2586;
  opentodo = 3050;
  qbittorrent = 8090;
  strata = 9292;
  suwayomi = 4567;
  uptimeKuma = 3001;
  zerobyte = 4096;

  grafana = {
    web = 3240;
    loki = 3241;
    alloy = 12345;
    victoriametrics = 3260;
    smartctlExporter = 3263;
    lokiGrpc = 9096;
  };

  ssh = {
    local = 22;
    public = 2222;
  };

  tangled = {
    web = 7820;
    ssh = 2223;
  };

  # Defaults without a non-breaking custom override interface.
  arrstack = {
    prowlarr = 9696;
    sonarr = 8989;
    radarr = 7878;
    shelfmark = 8084;
    cleanuparr = 11011;
    byparr = 8191;
  };
  jellyfin = 8096;
  wireguard.health = 9999;
  edgeTunnel = 51820;

  # Platform or upstream listeners, not application backend options.
  caddy = {
    http = 80;
    https = 443;
    admin = 2019;
  };
  crowdsec = {
    api = 8080;
    metrics = 6060;
  };
  ddclient.check = 9099;
  discordRpc = 6463;
  dropbox = 17500;
  dropboxLocal = [
    17600
    17603
  ];
  jellyfinDiscovery = 7359;
  llmnr = 5355;
  mdns = 5353;
  postgresql = 5432;
  steam = {
    dedicatedServer = 27015;
    remotePlay = [
      10400
      10401
      27031
      27032
      27033
      27034
      27035
      27036
      27037
    ];
  };
  t3code = 3773;
  tailscale = 41641;

  # Strata's llama-swap gives each running model the next port from here
  strataModels = 5800;
}
