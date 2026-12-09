{
  writeShellApplication,
  jq,
  openssl,
  sops,
}:

writeShellApplication {
  name = "caddy-ca";
  runtimeInputs = [
    jq
    openssl
    sops
  ];
  text = ''
    usage() {
      echo "Usage: nix run .#caddy-ca -- <host>"
      echo "Creates a root CA for <host>'s Caddy, limited to its server.domain."
      echo "Run from the root of the dotfiles repo."
    }

    if [ $# -ne 1 ] || [ "$1" = "-h" ] || [ "$1" = "--help" ]; then
      usage
      exit 1
    fi
    host=$1

    if [ ! -f flake.nix ] || [ ! -f .sops.yaml ]; then
      echo "error: run this from the root of the dotfiles repo" >&2
      exit 1
    fi
    secrets="secrets/$host/secrets.yaml"
    cert="nixos/configurations/$host/caddy-ca.crt"
    if [ ! -d "nixos/configurations/$host" ]; then
      echo "error: nixos/configurations/$host doesn't exist" >&2
      exit 1
    fi
    if [ -e "$cert" ]; then
      echo "error: $cert already exists. Delete it and caddy-ca-private-key in $secrets first to replace the CA" >&2
      exit 1
    fi
    if [ -f "$secrets" ] && grep -q '^caddy-ca-private-key:' "$secrets"; then
      echo "error: $secrets already has caddy-ca-private-key. Delete it and $cert first to replace the CA" >&2
      exit 1
    fi

    domain=$(nix eval --raw ".#nixosConfigurations.$host.config.server.domain" --apply "d: if d == null then \"\" else d")
    if [ -z "$domain" ]; then
      echo "error: $host has no server.domain set" >&2
      exit 1
    fi
    echo "Creating a root CA for $host, limited to $domain and its subdomains"

    # Keep the plaintext key in RAM only and remove it however the script exits
    tmp=$(mktemp -d -p "''${XDG_RUNTIME_DIR:?must be set so the key stays in RAM}")
    trap 'rm -rf "$tmp" "$secrets.new"' EXIT

    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -noenc \
      -keyout "$tmp/ca.key" -out "$tmp/ca.crt" -days 3650 -subj "/CN=$domain root CA" \
      -addext "basicConstraints=critical,CA:TRUE" \
      -addext "keyUsage=critical,keyCertSign,cRLSign" \
      -addext "nameConstraints=critical,permitted;DNS:$domain,excluded;IP:0.0.0.0/0.0.0.0,excluded;IP:::/::"

    openssl x509 -in "$tmp/ca.crt" -noout -ext nameConstraints

    # Edit a copy so a failed sops run leaves the host's secrets as they were
    if [ -f "$secrets" ]; then
      cp "$secrets" "$tmp/secrets.yaml"
      jq -Rs . "$tmp/ca.key" | sops set --value-stdin "$tmp/secrets.yaml" '["caddy-ca-private-key"]'
    else
      # Recipients come from .sops.yaml, which fails here if it has no rule for this host
      jq -Rs '{"caddy-ca-private-key": .}' "$tmp/ca.key" >"$tmp/plain.json"
      env -u SOPS_AGE_RECIPIENTS sops encrypt --filename-override "$secrets" \
        --input-type json --output-type yaml "$tmp/plain.json" >"$tmp/secrets.yaml"
    fi
    mkdir -p "secrets/$host"
    cp "$tmp/secrets.yaml" "$secrets.new"
    mv "$secrets.new" "$secrets"
    cp "$tmp/ca.crt" "$cert"

    echo
    echo "Added caddy-ca-private-key to $secrets and created $cert"
    echo "$host needs secrets.directory = \"\''${inputs.self}/secrets/$host\" and caddy.caCertificate = ./caddy-ca.crt in its configuration"
    echo "Run jj st so the flake sees both files, then switch $host to start using the CA"
  '';
}
