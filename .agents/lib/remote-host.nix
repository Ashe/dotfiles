# Describes a nixosConfiguration as an ssh target for remote.sh, as one line of text: ok <user> <address> <port>, or error <reason>
{ name, user }:
config:
let
  inherit (builtins)
    attrNames
    concatStringsSep
    elem
    filter
    head
    length
    ;
  users = config.users.users;
  wheel = config.users.groups.wheel.members;
  hasKeys = u: u.openssh.authorizedKeys.keys != [ ] || u.openssh.authorizedKeys.keyFiles != [ ];
  eligible = filter (
    n:
    let
      u = users.${n};
    in
    u.isNormalUser && (elem "wheel" u.extraGroups || elem n wheel) && hasKeys u
  ) (attrNames users);
  # NixOS defaults hostName to nixos, so a host that never set it is reached by its config name
  hostName =
    if config.networking.hostName == "" || config.networking.hostName == "nixos" then
      name
    else
      config.networking.hostName;
  domain = config.networking.domain;
  address = if domain == null || domain == "" then hostName else "${hostName}.${domain}";
  port = toString (head (config.services.openssh.ports ++ [ 22 ]));
  line = u: "ok ${u} ${address} ${port}";
in
if !config.services.openssh.enable then
  "error ${name} has no sshd, so it isn't a remote host"
else if elem user eligible then
  line user
else if length eligible == 1 then
  line (head eligible)
else if eligible == [ ] && hasKeys users.root then
  "error ${name} only lets root in, so it keeps no checkout and is deployed from another machine"
else if eligible == [ ] then
  "error ${name} has no normal user in wheel with authorized keys to log in as"
else
  "error ${name} has several users to log in as (${concatStringsSep ", " eligible}), and ${user} isn't one of them"
