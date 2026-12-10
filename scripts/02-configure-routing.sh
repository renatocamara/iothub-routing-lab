#!/usr/bin/env bash
# Recreates the routing layout being investigated:
#   - four "legacy" routes to the built-in events endpoint, all DISABLED
#   - two routes for HistoryUpdateMessage v1 and NewEventMessage v1, filtered by SystemGuid, to ep-listener
#   - one route for HeartbeatRequest filtered by SystemGuid to ep-hotpath
#   - fallback route ENABLED
# The queries filter on application properties (ObjectType, ObjectVersion, SystemGuid).
set -euo pipefail
source "$(dirname "$0")/config.sh"

echo "Custom endpoints (key based, using the Send rule of each event hub)..."
az iot hub message-endpoint create eventhub -n "$HUB" -g "$RG" \
  --endpoint-name "$EP_LISTENER" --connection-string "$(send_rule_cs "$EH_LISTENER")" -o none
az iot hub message-endpoint create eventhub -n "$HUB" -g "$RG" \
  --endpoint-name "$EP_HOTPATH" --connection-string "$(send_rule_cs "$EH_HOTPATH")" -o none

create_route() {  # name endpoint enabled condition
  printf 'Route %-42s -> %-12s enabled=%s\n' "$1" "$2" "$3"
  az iot hub message-route create -n "$HUB" -g "$RG" --route-name "$1" --endpoint-name "$2" \
    --source-type devicemessages --enabled "$3" --condition "$4" -o none
}

create_route route-historyupdate-v1-to-events         events false \
  "ObjectType = 'HistoryUpdateMessage' AND ObjectVersion = '1'"
create_route route-newevent-v2-to-events              events false \
  "ObjectType = 'NewEventMessage' AND ObjectVersion = '2'"
create_route route-systemcommandresponse-v1-to-events events false \
  "ObjectType = 'SystemCommandResponse' AND ObjectVersion = '1'"
create_route route-newevent-v1-to-events              events false \
  "ObjectType = 'NewEventMessage' AND ObjectVersion = '1'"
create_route route-historyupdate-v1-to-listener "$EP_LISTENER" true \
  "ObjectType = 'HistoryUpdateMessage' AND ObjectVersion = '1' AND SystemGuid = '$SYSTEM_GUID_TARGET'"
create_route route-newevent-v1-to-listener      "$EP_LISTENER" true \
  "ObjectType = 'NewEventMessage' AND ObjectVersion = '1' AND SystemGuid = '$SYSTEM_GUID_TARGET'"
create_route route-heartbeat-to-hotpath         "$EP_HOTPATH"  true \
  "ObjectType = 'HeartbeatRequest' AND SystemGuid = '$SYSTEM_GUID_TARGET'"

echo "Fallback route: enabled"
az iot hub message-route fallback set -n "$HUB" -g "$RG" --enabled true -o none

echo
az iot hub message-route list -n "$HUB" -g "$RG" \
  --query "[].{name:name, endpoint:endpointNames[0], enabled:isEnabled, condition:condition}" -o table

echo
echo "Routing configured. Next: ./scripts/03-export-env.sh"
