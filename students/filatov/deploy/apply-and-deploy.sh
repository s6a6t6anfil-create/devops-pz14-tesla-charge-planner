#!/usr/bin/env bash
set -euo pipefail
umask 077
: "${RUNNER_TEMP:?This script is for the reviewed GitHub Actions job}"
[[ "$PZ14_GATE" == true && "$GITHUB_REF" == refs/heads/main ]]
[[ "$DOCKER_USERNAME" =~ ^[a-z0-9][a-z0-9_-]*$ ]]
[[ "$AWS_ACCOUNT_ID" =~ ^[0-9]{12}$ && "$GITHUB_SHA" =~ ^[0-9a-f]{40}$ ]]
[[ "$TF_STATE_BUCKET" =~ ^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$ ]]
[[ "$TF_VAR_key_name" =~ ^[A-Za-z0-9._-]{1,255}$ ]]
[[ -n "$EC2_SSH_KEY_B64" ]]
export TF_IN_AUTOMATION=true AWS_DEFAULT_REGION=eu-north-1 AWS_REGION=eu-north-1
export TF_VAR_aws_account_id="$AWS_ACCOUNT_ID"
runner_ip=$(curl -4fsS --max-time 10 https://checkip.amazonaws.com)
python3 -c 'import ipaddress,sys; assert ipaddress.IPv4Address(sys.argv[1]).is_global; net=sys.argv[2]; assert not net or (ipaddress.IPv4Network(net).prefixlen==32 and ipaddress.IPv4Network(net).network_address.is_global)' "$runner_ip" "${PZ14_APP_CLIENT_CIDR:-}"
export TF_VAR_app_cidr="${PZ14_APP_CLIENT_CIDR:-}"
export TF_VAR_ssh_cidr="$runner_ip/32"
work=$(mktemp -d "$RUNNER_TEMP/pz14.XXXXXX")
trap 'rm -rf "$work"' EXIT
printf '%s' "$EC2_SSH_KEY_B64" | base64 --decode >"$work/key"
ssh-keygen -y -P '' -f "$work/key" >/dev/null

# State never goes to the public repository or a workflow artifact.
terraform -chdir=infra init -input=false -backend-config="bucket=$TF_STATE_BUCKET" -backend-config="key=students/filatov/pz14/terraform.tfstate" -backend-config="region=eu-north-1" -backend-config="encrypt=true" -backend-config="use_lockfile=true"
cleanup() {
  status=$?
  trap - EXIT
  export TF_VAR_ssh_cidr="" TF_VAR_app_cidr=""
  # Best effort after initialization. An expired AWS session or hard-killed
  # runner can prevent cleanup: operator must verify/revoke the two own rules.
  if [[ -d infra/.terraform ]]; then
    terraform -chdir=infra plan -input=false -var=ssh_cidr= -var=app_cidr= -target=aws_vpc_security_group_ingress_rule.ssh -target=aws_vpc_security_group_ingress_rule.app -out="$work/close.tfplan" &&
      terraform -chdir=infra show -json "$work/close.tfplan" | python3 deploy/check-close-plan.py &&
      terraform -chdir=infra apply -input=false "$work/close.tfplan" || status=1
  fi
  if [[ "${instance:-}" =~ ^i-[0-9a-f]{17}$ ]]; then
    aws ec2 stop-instances --instance-ids "$instance" --query 'StoppingInstances[].CurrentState.Name' --output text || status=1
  fi
  rm -rf "$work"
  exit "$status"
}
trap cleanup EXIT
terraform -chdir=infra validate
existing=$(terraform -chdir=infra output -raw instance_id 2>/dev/null || true)
if [[ "$existing" =~ ^i-[0-9a-f]{17}$ ]]; then
  tag=$(aws ec2 describe-instances --instance-ids "$existing" --query 'Reservations[0].Instances[0].Tags[?Key==`Project`].Value | [0]' --output text)
  [[ "$tag" == optima-devops-pz14 ]]
  instance="$existing"
  previous_state=$(aws ec2 describe-instances --instance-ids "$instance" --query 'Reservations[0].Instances[0].State.Name' --output text)
  if [[ "$previous_state" == stopping ]]; then
    aws ec2 wait instance-stopped --instance-ids "$instance"
    previous_state=stopped
  fi
  if [[ "$previous_state" == stopped ]]; then
    aws ec2 start-instances --instance-ids "$instance" --query 'StartingInstances[].CurrentState.Name' --output text
    aws ec2 wait instance-running --instance-ids "$instance"
  fi
fi
terraform -chdir=infra plan -input=false -var="ssh_cidr=$TF_VAR_ssh_cidr" -var="app_cidr=$TF_VAR_app_cidr" -out="$work/create.tfplan"
terraform -chdir=infra show -json "$work/create.tfplan" | python3 -c '
import json
import sys

plan = json.load(sys.stdin)
if any(item["type"] == "aws_instance" and "delete" in item["change"]["actions"]
       for item in plan.get("resource_changes", [])):
    sys.exit("Refusing to replace or delete the deployment instance.")
'
terraform -chdir=infra apply -input=false "$work/create.tfplan"
instance=$(terraform -chdir=infra output -raw instance_id)
[[ "$instance" =~ ^i-[0-9a-f]{17}$ ]]
instance_state=$(aws ec2 describe-instances --instance-ids "$instance" --query 'Reservations[0].Instances[0].State.Name' --output text)
if [[ "$instance_state" == stopped ]]; then
  aws ec2 start-instances --instance-ids "$instance" --query 'StartingInstances[].CurrentState.Name' --output text
fi
aws ec2 wait instance-status-ok --instance-ids "$instance"
ip=$(aws ec2 describe-instances --instance-ids "$instance" --query 'Reservations[0].Instances[0].PublicIpAddress' --output text)
python3 -c 'import ipaddress,sys; assert ipaddress.IPv4Address(sys.argv[1]).is_global' "$ip"
# Never trust a key collected only with unverified ssh-keyscan.
for i in {1..60}; do
  ssh-keyscan -T 5 -t ed25519 "$ip" >"$work/candidate" 2>/dev/null || true
  if aws ec2 get-console-output --instance-id "$instance" --latest --output json |
       python3 deploy/known_host.py "$instance" "$ip" "$work/candidate" >"$work/known_hosts"; then break; fi
  [[ "$i" != 60 ]] || exit 1
  sleep 5
done
ssh_opts=(-i "$work/key" -o IdentitiesOnly=yes -o UserKnownHostsFile="$work/known_hosts" -o StrictHostKeyChecking=yes -o BatchMode=yes -o ConnectTimeout=10)
ssh "${ssh_opts[@]}" "ubuntu@$ip" 'sudo cloud-init status --wait >/dev/null || true'
if ! ssh "${ssh_opts[@]}" "ubuntu@$ip" 'command -v docker >/dev/null'; then
  ssh "${ssh_opts[@]}" "ubuntu@$ip" 'sudo -n bash -s' <infra/bootstrap.sh
fi
image="$DOCKER_USERNAME/tesla-charge-planner:$GITHUB_SHA"
ssh "${ssh_opts[@]}" "ubuntu@$ip" "bash -s -- '$image' '$instance'" <deploy/run-container.sh
printf 'Verified PZ14 instance %s at %s\n' "$instance" "$ip"
# The app-client /32 may visit TCP3000 during the job; cleanup closes it afterwards.
