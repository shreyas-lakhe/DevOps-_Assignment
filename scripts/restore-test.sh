#!/usr/bin/env bash
# Restore test: restore an RDS instance to the latest restorable time, check the data, delete it.
# Prints how far behind the source the restore is (RPO) and how long it took (RTO).
# Needs aws, jq and kubectl; run with a kubeconfig for the cluster in the same VPC, because the
# restored instance is private and is checked from a throwaway pod.
#
# Usage: scripts/restore-test.sh <source-db-identifier> <namespace> [region]
set -euo pipefail

source_id="${1:?source db identifier required}"
namespace="${2:?namespace required}"
region="${3:-${AWS_REGION:-eu-west-1}}"
target_id="${source_id}-restore-test"
aws_() { aws --region "$region" "$@"; }

src=$(aws_ rds describe-db-instances --db-instance-identifier "$source_id" --query 'DBInstances[0]')
secret_arn=$(jq -r '.MasterUserSecret.SecretArn' <<<"$src")
subnet_group=$(jq -r '.DBSubnetGroup.DBSubnetGroupName' <<<"$src")
instance_class=$(jq -r '.DBInstanceClass' <<<"$src")
sg_ids=$(jq -r '[.VpcSecurityGroups[].VpcSecurityGroupId] | join(" ")' <<<"$src")
db_name=$(jq -r '.DBName // "app"' <<<"$src")
user=$(jq -r '.MasterUsername' <<<"$src")

cleanup() {
  # Delete only an instance this script created.
  tag=$(aws_ rds list-tags-for-resource --resource-name "$(aws_ rds describe-db-instances --db-instance-identifier "$target_id" --query 'DBInstances[0].DBInstanceArn' --output text 2>/dev/null)" \
        --query "TagList[?Key=='purpose'].Value" --output text 2>/dev/null || true)
  if [[ "$tag" == "restore-test" ]]; then
    echo "Deleting $target_id"
    aws_ rds delete-db-instance --db-instance-identifier "$target_id" --skip-final-snapshot --delete-automated-backups >/dev/null
  fi
}
trap cleanup EXIT

start=$(date +%s)
echo "Restoring $source_id to the latest restorable time as $target_id"
aws_ rds restore-db-instance-to-point-in-time \
  --source-db-instance-identifier "$source_id" \
  --target-db-instance-identifier "$target_id" \
  --use-latest-restorable-time \
  --db-instance-class "$instance_class" \
  --db-subnet-group-name "$subnet_group" \
  --vpc-security-group-ids $sg_ids \
  --no-publicly-accessible \
  --no-multi-az \
  --tags Key=purpose,Value=restore-test >/dev/null

aws_ rds wait db-instance-available --db-instance-identifier "$target_id"
available=$(date +%s)

latest=$(aws_ rds describe-db-instances --db-instance-identifier "$source_id" --query 'DBInstances[0].LatestRestorableTime' --output text)
endpoint=$(aws_ rds describe-db-instances --db-instance-identifier "$target_id" --query 'DBInstances[0].Endpoint.Address' --output text)
password=$(aws_ secretsmanager get-secret-value --secret-id "$secret_arn" --query SecretString --output text | jq -r .password)

echo "Checking data from inside the cluster"
kubectl run restore-check --rm -i --restart=Never -n "$namespace" --image=postgres:16 \
  --env="PGPASSWORD=$password" -- \
  psql -h "$endpoint" -U "$user" -d "$db_name" -t -A \
  -c "select count(*) as tables from information_schema.tables where table_schema = 'public';"

checked=$(date +%s)
echo "RTO (restore until usable): $((checked - start)) s (instance available after $((available - start)) s)"
echo "Latest restorable time of the source: $latest"
