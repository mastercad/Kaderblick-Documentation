#!/bin/bash
set -euo pipefail

if [[ ${EUID} != 0 || $# != 1 ]]; then
    echo "Usage as root: $0 CI_PUBLIC_KEY_FILE" >&2
    exit 64
fi

directory=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
read -r type key _ < "$1"
[[ $type == ssh-ed25519 && $key =~ ^[A-Za-z0-9+/=]+$ ]] || exit 64
account=kaderblick_ci_docs
if ! id "$account" >/dev/null 2>&1; then
    useradd --system --home-dir "/var/lib/$account" --shell /bin/bash "$account"
fi

install -d -m 0755 "/var/lib/$account" "/var/lib/$account/.ssh" /usr/local/libexec /etc/kaderblick
install -m 0755 "$directory/hetzner-deploy-docs.sh" /usr/local/libexec/kaderblick-deploy-docs
install -m 0644 "$directory/docker-compose.hetzner.yaml" /etc/kaderblick/docker-compose.docs.yaml
entrypoint=$(mktemp /usr/local/libexec/.kaderblick-docs-ssh.XXXXXX)
cat > "$entrypoint" <<'SCRIPT'
#!/bin/bash
set -euo pipefail
request=${SSH_ORIGINAL_COMMAND-}
if [[ ! $request =~ ^docs-deploy\ [0-9a-f]{40}$ ]]; then
    echo 'Only the documentation deployment operation is allowed' >&2
    exit 64
fi
printf '%s\n' "$request" | /usr/bin/sudo -n /usr/local/libexec/kaderblick-deploy-docs
SCRIPT
chmod 0755 "$entrypoint"
mv -T "$entrypoint" /usr/local/libexec/kaderblick-docs-ssh
sudoers=$(mktemp)
trap 'unlink "$sudoers"' EXIT
printf '%s\n' "$account ALL=(root) NOPASSWD: /usr/local/libexec/kaderblick-deploy-docs \"\"" > "$sudoers"
visudo -cf "$sudoers"
install -m 0440 "$sudoers" /etc/sudoers.d/kaderblick-deploy-docs
printf 'restrict,command="/usr/local/libexec/kaderblick-docs-ssh" %s %s\n' "$type" "$key" \
    > "/var/lib/$account/.ssh/authorized_keys"
chmod 0644 "/var/lib/$account/.ssh/authorized_keys"
