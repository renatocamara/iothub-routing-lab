#!/usr/bin/env bash
# Shared settings for every lab script. Sourced by the other scripts, do not run it directly.
# Override any value by exporting an environment variable with the same name before running.

if [[ -z "${LAB_SUFFIX:-}" ]]; then
  echo "Set LAB_SUFFIX first, for example: export LAB_SUFFIX=abc12  (lowercase letters and digits, 3 to 8 chars)" >&2
  exit 1
fi

LOCATION="${LAB_LOCATION:-eastus}"
RG="${LAB_RG:-rg-iothub-routing-lab-$LAB_SUFFIX}"
HUB="${LAB_HUB:-iothub-routing-lab-$LAB_SUFFIX}"
# F1 (Free) is enough for this lab. Only one Free hub is allowed per subscription; use S1 if you already have one.
HUB_SKU="${LAB_HUB_SKU:-F1}"
DEVICE_ID="${LAB_DEVICE:-sim-device-01}"

EH_NS="${LAB_EH_NS:-ehns-routing-lab-$LAB_SUFFIX}"
EH_LISTENER="listener"   # plays the role of the custom "listener" endpoint
EH_HOTPATH="hotpath"     # plays the role of the custom "hot path" endpoint

EP_LISTENER="ep-listener"
EP_HOTPATH="ep-hotpath"

# Placeholder SystemGuid values. These are NOT real customer identifiers.
# TARGET is the GUID the custom routes filter on. OTHER simulates a different system.
SYSTEM_GUID_TARGET="${LAB_SYSTEM_GUID:-11111111-2222-3333-4444-555555555555}"
SYSTEM_GUID_OTHER="${LAB_SYSTEM_GUID_OTHER:-aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee}"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="$REPO_ROOT/.env"
PYTHON="${PYTHON:-python3}"

send_rule_cs() {  # connection string IoT Hub uses to send to an event hub
  az eventhubs eventhub authorization-rule keys list -n iothub-send --eventhub-name "$1" \
    --namespace-name "$EH_NS" -g "$RG" --query primaryConnectionString -o tsv
}

listen_rule_cs() {  # connection string the consumer uses to read an event hub
  az eventhubs eventhub authorization-rule keys list -n consumer-listen --eventhub-name "$1" \
    --namespace-name "$EH_NS" -g "$RG" --query primaryConnectionString -o tsv
}

create_event_hub() {  # event hub plus least privilege rules: Send for IoT Hub, Listen for the consumer
  az eventhubs eventhub create -n "$1" --namespace-name "$EH_NS" -g "$RG" --partition-count 2 -o none
  az eventhubs eventhub authorization-rule create -n iothub-send --eventhub-name "$1" \
    --namespace-name "$EH_NS" -g "$RG" --rights Send -o none
  az eventhubs eventhub authorization-rule create -n consumer-listen --eventhub-name "$1" \
    --namespace-name "$EH_NS" -g "$RG" --rights Listen -o none
}

wait_for_consumer() {
  echo "Start the consumer in another terminal first:"
  echo "  python3 src/consume.py --endpoint all --seconds 120"
  read -r -p "Press Enter when the consumer is listening "
}
