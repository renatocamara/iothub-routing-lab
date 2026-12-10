# Creates the lab infrastructure:
#   - resource group
#   - IoT Hub (Free tier by default) and one simulated device identity
#   - Event Hubs namespace (Basic) with two event hubs used as custom routing endpoints
#   - Send rules (used by IoT Hub) and Listen rules (used by the consumer) on each event hub
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\config.ps1"

Write-Host "Making sure the azure-iot extension is installed and current..."
az extension add --name azure-iot --upgrade --only-show-errors | Out-Null

Write-Host "Resource group: $ResourceGroup ($Location)"
Invoke-Az group create -n $ResourceGroup -l $Location -o none

Write-Host "IoT Hub: $HubName ($HubSku)"
Invoke-Az iot hub create -n $HubName -g $ResourceGroup -l $Location --sku $HubSku --partition-count 2 -o none

Write-Host "Device identity: $DeviceId"
Invoke-Az iot hub device-identity create -n $HubName -d $DeviceId -o none

Write-Host "Event Hubs namespace: $EhNamespace (Basic)"
Invoke-Az eventhubs namespace create -n $EhNamespace -g $ResourceGroup -l $Location --sku Basic -o none

foreach ($hub in @($EhListener, $EhHotPath)) {
    Write-Host "Event hub: $hub"
    Invoke-Az eventhubs eventhub create -n $hub --namespace-name $EhNamespace -g $ResourceGroup --partition-count 2 -o none

    # Least privilege: IoT Hub only needs Send, the consumer only needs Listen.
    Invoke-Az eventhubs eventhub authorization-rule create -n 'iothub-send' --eventhub-name $hub `
        --namespace-name $EhNamespace -g $ResourceGroup --rights Send -o none
    Invoke-Az eventhubs eventhub authorization-rule create -n 'consumer-listen' --eventhub-name $hub `
        --namespace-name $EhNamespace -g $ResourceGroup --rights Listen -o none
}

Write-Host ""
Write-Host "Infrastructure ready. Next: .\scripts\02-configure-routing.ps1"
