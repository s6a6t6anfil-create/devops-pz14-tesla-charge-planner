#!/usr/bin/env bash
set -euo pipefail
. /etc/os-release
[[ "$ID" == ubuntu && "$VERSION_ID" == 24.04 ]]
# Bound this training session; stopping is not a billing cap or disk cleanup.
shutdown -h +110 "Optima PZ14 approved lab window"
apt-get update -qq
DEBIAN_FRONTEND=noninteractive apt-get install -y ca-certificates curl
install -m 0755 -d /etc/apt/keyrings
curl -fsSL --retry 3 https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
chmod 0644 /etc/apt/keyrings/docker.asc
printf '%s\n' 'deb [arch=amd64 signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu noble stable' >/etc/apt/sources.list.d/docker.list
apt-get update -qq
DEBIAN_FRONTEND=noninteractive apt-get install -y docker-ce docker-ce-cli containerd.io
systemctl enable --now docker
# Public host key only, delivered through authenticated AWS console output.
# No private keys, tokens, passwords or app data are written to the console.
{ printf 'OPTIMA_PZ14_HOSTKEY '; cat /etc/ssh/ssh_host_ed25519_key.pub; } >/dev/console
