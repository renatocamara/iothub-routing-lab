# Scenario 3: a custom endpoint becomes unhealthy (for example after a migration or a key rotation).
#
# -Break -Method KeyRotation    (default) renews the primary key of the Send rule used by ep-hotpath.
#                               The endpoint still holds the old connection string, so sends are rejected.
# -Break -Method DeleteEventHub deletes the "hotpath" event hub, so the endpoint points to nothing.
# (no switch)                   sends HeartbeatRequest messages and shows endpoint health.
# -Fix                          recreates what is missing and updates ep-hotpath with a valid connection string.
#
# Messages for an unhealthy endpoint are retried by IoT Hub. They do not go to events or to fallback.
param([switch]$Break, [switch]$Fix, [ValidateSet('KeyRotation', 'DeleteEventHub')][string]$Method = 'KeyRotation')
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\config.ps1"

if ($Break) {
    if ($Method -eq 'KeyRotation') {
        Write-Host "Renewing PrimaryKey of rule iothub-send on event hub $EhHotPath"
        Invoke-Az eventhubs eventhub authorization-rule keys renew -n 'iothub-send' --eventhub-name $EhHotPath `
            --namespace-name $EhNamespace -g $ResourceGroup --key PrimaryKey -o none
    } else {
        Write-Host "Deleting event hub $EhHotPath"
        Invoke-Az eventhubs eventhub delete -n $EhHotPath --namespace-name $EhNamespace -g $ResourceGroup
    }
    Write-Host "Broken. Now run this script without switches to send traffic and watch the health change."
    Write-Host "The status can take several minutes to move from healthy to unhealthy."
    return
}

if ($Fix) {
    $exists = az eventhubs eventhub list --namespace-name $EhNamespace -g $ResourceGroup --query "[?name=='$EhHotPath'].name" -o tsv
    if (-not $exists) {
        Write-Host "Recreating event hub $EhHotPath and its rules"
        Invoke-Az eventhubs eventhub create -n $EhHotPath --namespace-name $EhNamespace -g $ResourceGroup --partition-count 2 -o none
        Invoke-Az eventhubs eventhub authorization-rule create -n 'iothub-send' --eventhub-name $EhHotPath `
            --namespace-name $EhNamespace -g $ResourceGroup --rights Send -o none
        Invoke-Az eventhubs eventhub authorization-rule create -n 'consumer-listen' --eventhub-name $EhHotPath `
            --namespace-name $EhNamespace -g $ResourceGroup --rights Listen -o none
    }
    $conn = az eventhubs eventhub authorization-rule keys list -n 'iothub-send' --eventhub-name $EhHotPath `
        --namespace-name $EhNamespace -g $ResourceGroup --query primaryConnectionString -o tsv
    Write-Host "Updating endpoint $EndpointHotPath with the current connection string"
    Invoke-Az iot hub message-endpoint update eventhub -n $HubName -g $ResourceGroup --endpoint-name $EndpointHotPath -c $conn -o none
    Write-Host "Fixed. If the event hub was recreated, run scripts/03-export-env.ps1 again so the consumer gets the new key."
    return
}

$sender = Join-Path $RepoRoot 'src/send_messages.py'
Write-Host "Sending 5 HeartbeatRequest messages for the target SystemGuid..."
python $sender --mode props --object-type HeartbeatRequest --guid target --count 5
Write-Host ""
& "$PSScriptRoot\..\diagnostics.ps1" -LookbackMinutes 30
Write-Host ""
Write-Host "Look for ep-hotpath with status unhealthy or dead and a lastKnownError (for example Unauthorized or NotFound)."
Write-Host "Those heartbeats will not appear on [builtin]: fallback only covers messages that match no route."
