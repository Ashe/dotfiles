{
  writeShellApplication,
  openssl,
  sops,
}:

writeShellApplication {
  name = "caddy-ca";
  runtimeInputs = [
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
    key_sops="secrets/$host/caddy-ca-key.sops"
    cert="secrets/$host/caddy-ca.crt"
    for f in "$key_sops" "$cert"; do
      if [ -e "$f" ]; then
        echo "error: $f already exists. Delete both files first to replace the CA" >&2
        exit 1
      fi
    done

    domain=$(nix eval --raw ".#nixosConfigurations.$host.config.server.domain" --apply "d: if d == null then \"\" else d")
    if [ -z "$domain" ]; then
      echo "error: $host has no server.domain set" >&2
      exit 1
    fi
    echo "Creating a root CA for $host, limited to $domain and its subdomains"

    # Keep the plaintext key in RAM only and remove it however the script exits
    tmp=$(mktemp -d -p "''${XDG_RUNTIME_DIR:?must be set so the key stays in RAM}")
    trap 'rm -rf "$tmp"' EXIT

    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -noenc \
      -keyout "$tmp/ca.key" -out "$tmp/ca.crt" -days 3650 -subj "/CN=$domain root CA" \
      -addext "basicConstraints=critical,CA:TRUE" \
      -addext "keyUsage=critical,keyCertSign,cRLSign" \
      -addext "nameConstraints=critical,permitted;DNS:$domain,excluded;IP:0.0.0.0/0.0.0.0,excluded;IP:::/::"

    openssl x509 -in "$tmp/ca.crt" -noout -ext nameConstraints

    # Recipients come from .sops.yaml, which fails here if it has no rule for this host
    env -u SOPS_AGE_RECIPIENTS sops encrypt --filename-override "$key_sops" \
      --input-type binary --output-type binary "$tmp/ca.key" >"$tmp/ca-key.sops"
    mv "$tmp/ca-key.sops" "$key_sops"
    cp "$tmp/ca.crt" "$cert"

    echo
    echo "Created $key_sops and $cert"
    echo "Run jj st so the flake sees both files, then switch $host to start using the CA"
  '';
}
