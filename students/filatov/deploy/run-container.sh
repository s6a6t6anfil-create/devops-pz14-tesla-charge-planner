#!/usr/bin/env bash
set -euo pipefail
image="${1:?image required}";expected="${2:?instance ID required}"
[[ "$image" =~ ^[a-z0-9][a-z0-9_-]*/tesla-charge-planner:[0-9a-f]{40}$ ]]
[[ "$expected" =~ ^i-[0-9a-f]{17}$ ]]
token=$(curl -fsS --max-time 5 -X PUT -H 'X-aws-ec2-metadata-token-ttl-seconds: 60' http://169.254.169.254/latest/api/token)
actual=$(curl -fsS --max-time 5 -H "X-aws-ec2-metadata-token: $token" http://169.254.169.254/latest/meta-data/instance-id)
[[ "$actual" == "$expected" ]]
sudo -n docker pull "$image"
if sudo -n docker inspect optima-pz14 >/dev/null 2>&1; then
  label=$(sudo -n docker inspect --format '{{index .Config.Labels "optima.project"}}' optima-pz14)
  [[ "$label" == pz14 ]] || { echo 'Refusing to replace an unrelated container.' >&2; exit 1; }
  sudo -n docker rm -f optima-pz14
fi
sudo -n docker run -d --name optima-pz14 --label optima.project=pz14 --restart unless-stopped --read-only --cap-drop ALL --security-opt no-new-privileges --memory 192m --cpus .5 -p 3000:3000 "$image"
for i in {1..30}; do
  curl -fsS --max-time 3 http://127.0.0.1:3000/healthz >/dev/null && break
  [[ "$i" != 30 ]] || exit 1
  sleep 2
done
curl -fsS --max-time 5 -H 'Content-Type: application/json' -d '{"capacityKwh":75,"currentPercent":20,"targetPercent":80,"powerKw":7.4,"pricePerKwh":8,"efficiencyPercent":90}' http://127.0.0.1:3000/api/plan |
 python3 -c 'import json,sys; r=json.load(sys.stdin); assert r["gridEnergyKwh"]==50 and r["cost"]==400; print("PASS actual deployed charge calculation")'
for i in {1..30}; do
  state=$(sudo -n docker inspect --format '{{.State.Health.Status}}' optima-pz14)
  [[ "$state" == healthy ]] && break
  [[ "$i" != 30 ]] || exit 1
  sleep 2
done
sudo -n docker inspect --format '{{.State.Status}} {{.State.Health.Status}}' optima-pz14
