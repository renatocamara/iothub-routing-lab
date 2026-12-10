#!/usr/bin/env bash
# Creates the lab infrastructure:
#   - resource group
#   - IoT Hub (Free tier by default) and one simulated device identity
#   - Event Hubs namespace (Basic) with two event hubs used as custom routing endpoints
#   - Send rules (used by IoT Hub) and Listen rules (used by the consumer) on each event hub
set -euo pipefail
source "$(dirname "$0")/config.sh"

echo "Making sure the azure-iot extension is installed and current..."
az extension add --name azure-iot --upgrade --only-show-errors

echo "Resource group: $RG ($LOCATION)"
az group create -n "$RG" -l "$LOCATION" -o none

echo "IoT Hub: $HUB ($HUB_SKU)"
az iot hub create -n "$HUB" -g "$RG" -l "$LOCATION" --sku "$HUB_SKU" --partition-count 2 -o none

echo "Device identity: $DEVICE_ID"
az iot hub device-identity create -n "$HUB" -d "$DEVICE_ID" -o none

echo "Event Hubs namespace: $EH_NS (Basic)"
az eventhubs namespace create -n "$EH_NS" -g "$RG" -l "$LOCATION" --sku Basic -o none

for eh in "$EH_LISTENER" "$EH_HOTPATH"; do
  echo "Event hub: $eh"
  create_event_hub "$eh"
done

echo
echo "Infrastructure ready. Next: ./scripts/02-configure-routing.sh"
