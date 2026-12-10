#!/usr/bin/env bash
# Deletes everything the lab created by removing the resource group.
# Usage: ./scripts/99-cleanup.sh [--yes]
set -euo pipefail
source "$(dirname "$0")/config.sh"

if [[ "${1:-}" != "--yes" ]]; then
  read -r -p "Delete resource group '$RG' and everything in it? (y/N) " answer
  [[ "$answer" =~ ^[yY]$ ]] || { echo "Cancelled."; exit 0; }
fi
az group delete -n "$RG" --yes --no-wait
rm -f "$ENV_FILE"
echo "Deletion started for $RG. Check progress with: az group show -n $RG"
