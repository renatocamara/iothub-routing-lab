# Writes a local .env file (git ignored) with the connection strings used by the Python tools.
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\config.ps1"

function Get-ListenConnectionString([string]$EventHub) {
    az eventhubs eventhub authorization-rule keys list -n 'consumer-listen' --eventhub-name $EventHub `
        --namespace-name $EhNamespace -g $ResourceGroup --query primaryConnectionString -o tsv
}

$device  = az iot hub device-identity connection-string show -n $HubName -d $DeviceId --query connectionString -o tsv
# Event Hub compatible connection string of the built-in "events" endpoint (includes EntityPath).
$builtin = az iot hub connection-string show -n $HubName --default-eventhub --policy-name service --query connectionString -o tsv

$lines = @(
    "DEVICE_CONNECTION_STRING=$device",
    "BUILTIN_EVENTS_CONNECTION_STRING=$builtin",
    "LISTENER_CONNECTION_STRING=$(Get-ListenConnectionString $EhListener)",
    "HOTPATH_CONNECTION_STRING=$(Get-ListenConnectionString $EhHotPath)",
    "SYSTEM_GUID_TARGET=$SystemGuidTarget",
    "SYSTEM_GUID_OTHER=$SystemGuidOther"
)
foreach ($l in $lines) { if ($l -match '=$') { throw "Empty value in: $l" } }

Set-Content -Path $EnvFile -Value $lines -Encoding utf8
Write-Host "Wrote $EnvFile (contains secrets, do not commit it)."
