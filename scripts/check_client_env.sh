#!/usr/bin/env bash
# Fails if the env file bundled into the app contains anything but public keys.
# Usage: scripts/check_client_env.sh [.env.client]
set -euo pipefail

file="${1:-.env.client}"
allowed='^(SUPABASE_URL|SUPABASE_ANON_KEY|ENABLE_CLIENT_REALTIME_WORKER)$'

if [ ! -f "$file" ]; then
  echo "❌ $file not found (copy .env.client.example)" >&2
  exit 1
fi

status=0
while IFS= read -r line; do
  case "$line" in ''|\#*) continue ;; esac
  key="${line%%=*}"
  if ! [[ "$key" =~ $allowed ]]; then
    echo "❌ $file: '$key' is not allowed in the bundled client env" >&2
    status=1
  fi
done < "$file"

if grep -qiE 'service_role|private_key' "$file"; then
  echo "❌ $file contains privileged credentials" >&2
  status=1
fi

if grep -qE '^\s*-\s*\.env\s*$' pubspec.yaml; then
  echo "❌ pubspec.yaml bundles .env; bundle .env.client instead" >&2
  status=1
fi

[ "$status" -eq 0 ] && echo "✅ $file contains only public client keys"
exit "$status"
