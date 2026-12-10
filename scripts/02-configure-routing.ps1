# Recreates the routing layout being investigated:
#   - four "legacy" routes to the built-in events endpoint, all DISABLED
#   - two routes for HistoryUpdateMessage v1 and NewEventMessage v1, filtered by SystemGuid, to ep-listener
#   - one route for HeartbeatRequest filtered by SystemGuid to ep-hotpath
#   - fallback route ENABLED
# The queries filter on application properties (ObjectType, ObjectVersion, SystemGuid).
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\config.ps1"

function Get-SendConnectionString([string]$EventHub) {
    az eventhubs eventhub authorization-rule keys list -n 'iothub-send' --eventhub-name $EventHub `
        --namespace-name $EhNamespace -g $ResourceGroup --query primaryConnectionString -o tsv
}

Write-Host "Custom endpoints (key based, using the Send rule of each event hub)..."
Invoke-Az iot hub message-endpoint create eventhub -n $HubName -g $ResourceGroup `
    --endpoint-name $EndpointListener --connection-string (Get-SendConnectionString $EhListener) -o none
Invoke-Az iot hub message-endpoint create eventhub -n $HubName -g $ResourceGroup `
    --endpoint-name $EndpointHotPath --connection-string (Get-SendConnectionString $EhHotPath) -o none

# name, endpoint, condition, enabled
$routes = @(
    @('route-historyupdate-v1-to-events',        'events', "ObjectType = 'HistoryUpdateMessage' AND ObjectVersion = '1'",  'false'),
    @('route-newevent-v2-to-events',             'events', "ObjectType = 'NewEventMessage' AND ObjectVersion = '2'",       'false'),
    @('route-systemcommandresponse-v1-to-events','events', "ObjectType = 'SystemCommandResponse' AND ObjectVersion = '1'", 'false'),
    @('route-newevent-v1-to-events',             'events', "ObjectType = 'NewEventMessage' AND ObjectVersion = '1'",       'false'),
    @('route-historyupdate-v1-to-listener', $EndpointListener,
        "ObjectType = 'HistoryUpdateMessage' AND ObjectVersion = '1' AND SystemGuid = '$SystemGuidTarget'", 'true'),
    @('route-newevent-v1-to-listener',      $EndpointListener,
        "ObjectType = 'NewEventMessage' AND ObjectVersion = '1' AND SystemGuid = '$SystemGuidTarget'", 'true'),
    @('route-heartbeat-to-hotpath',         $EndpointHotPath,
        "ObjectType = 'HeartbeatRequest' AND SystemGuid = '$SystemGuidTarget'", 'true')
)

foreach ($r in $routes) {
    Write-Host ("Route {0,-42} -> {1,-12} enabled={2}" -f $r[0], $r[1], $r[3])
    Invoke-Az iot hub message-route create -n $HubName -g $ResourceGroup `
        --route-name $r[0] --endpoint-name $r[1] --source-type devicemessages `
        --condition $r[2] --enabled $r[3] -o none
}

Write-Host "Fallback route: enabled"
Invoke-Az iot hub message-route fallback set -n $HubName -g $ResourceGroup --enabled true -o none

Write-Host ""
Invoke-Az iot hub message-route list -n $HubName -g $ResourceGroup `
    --query "[].{name:name, endpoint:endpointNames[0], enabled:isEnabled, condition:condition}" -o table

Write-Host ""
Write-Host "Routing configured. Next: .\scripts\03-export-env.ps1"
