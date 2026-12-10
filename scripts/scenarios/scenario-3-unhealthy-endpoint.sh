#!/usr/bin/env bash
# Scenario 3: a custom endpoint becomes unhealthy (for example after a migration or a key rotation).
#
# Usage: ./scripts/scenarios/scenario-3-unhealthy-endpoint.sh [--break [key-rotation|delete-event-hub] | --fix]
#
# --break key-rotation      (default) renews the primary key of the Send rule used by ep-hotpath.
#                           The endpoint still holds the old connection string, so sends are rejected.
# --break delete-event-hub  deletes the "hotpath" event hub, so the endpoint points to nothing.
# (no option)               sends HeartbeatRequest messages and shows endpoint health.
# --fix                     recreates what is missing and updates ep-hotpath with a valid connection string.
#
# Messages for an unhealthy endpoint are retried by IoT Hub. They do not go to events or to fallback.
set -euo pipefail
source "$(dirname "$0")/../config.sh"

case "${1:-}" in
  --break)
    method="${2:-key-rotation}"
    if [[ "$method" == "key-rotation" ]]; then
      echo "Renewing PrimaryKey of rule iothub-send on event hub $EH_HOTPATH"
      az eventhubs eventhub authorization-rule keys renew -n iothub-send --eventhub-name "$EH_HOTPATH" \
        --namespace-name "$EH_NS" -g "$RG" --key PrimaryKey -o none
    elif [[ "$method" == "delete-event-hub" ]]; then
      echo "Deleting event hub $EH_HOTPATH"
      az eventhubs eventhub delete -n "$EH_HOTPATH" --namespace-name "$EH_NS" -g "$RG"
    else
      echo "Unknown method: $method (use key-rotation or delete-event-hub)" >&2; exit 1
    fi
    echo "Broken. Now run this script without options to send traffic and watch the health change."
    echo "The status can take several minutes to move from healthy to unhealthy."
    ;;
  --fix)
    exists="$(az eventhubs eventhub list --namespace-name "$EH_NS" -g "$RG" --query "[?name=='$EH_HOTPATH'].name" -o tsv)"
    if [[ -z "$exists" ]]; then
      echo "Recreating event hub $EH_HOTPATH and its rules"
      create_event_hub "$EH_HOTPATH"
    fi
    echo "Updating endpoint $EP_HOTPATH with the current connection string"
    az iot hub message-endpoint update eventhub -n "$HUB" -g "$RG" --endpoint-name "$EP_HOTPATH" \
      -c "$(send_rule_cs "$EH_HOTPATH")" -o none
    echo "Fixed. If the event hub was recreated, run ./scripts/03-export-env.sh again so the consumer gets the new key."
    ;;
  "")
    echo "Sending 5 HeartbeatRequest messages for the target SystemGuid..."
    "$PYTHON" "$REPO_ROOT/src/send_messages.py" --mode props --object-type HeartbeatRequest --guid target --count 5
    echo
    "$(dirname "$0")/../diagnostics.sh" 30
    echo
    echo "Look for ep-hotpath with status unhealthy or dead and a lastKnownError (for example Unauthorized or NotFound)."
    echo "Those heartbeats will not appear on [builtin]: fallback only covers messages that match no route."
    ;;
  *)
    echo "Unknown option: $1" >&2; exit 1 ;;
esac
