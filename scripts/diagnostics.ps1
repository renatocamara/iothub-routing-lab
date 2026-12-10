# Diagnostics for message routing:
#   1. Endpoint health (REST "Get Endpoint Health" through az rest)
#   2. Routing metrics: delivered, fallback, orphaned, dropped, incompatible, per endpoint egress
#   3. Current routes and fallback state
param(
    [int]$LookbackMinutes = 60
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\config.ps1"

$hubId = az iot hub show -n $HubName -g $ResourceGroup --query id -o tsv

Write-Host "=== Endpoint health ===" -ForegroundColor Cyan
# Statuses: healthy, unhealthy (IoT Hub is retrying), dead (retries exhausted), degraded, unknown (no traffic yet).
Invoke-Az rest --method get `
    --url "https://management.azure.com$hubId/routingEndpointsHealth?api-version=2023-06-30" `
    --query "value[].{endpoint:endpointId, status:healthStatus, lastKnownError:lastKnownError, lastSuccess:lastSuccessfulSendAttemptTime}" -o table

Write-Host ""
Write-Host "=== Routing metrics, last $LookbackMinutes minutes (Total) ===" -ForegroundColor Cyan
Write-Host "Metrics can take a few minutes to show up after messages are sent."
$start = (Get-Date).ToUniversalTime().AddMinutes(-$LookbackMinutes).ToString('yyyy-MM-ddTHH:mm:ssZ')
$metrics = @(
    'd2c.telemetry.ingress.success',
    'd2c.telemetry.egress.success',
    'd2c.telemetry.egress.fallback',
    'd2c.telemetry.egress.orphaned',
    'd2c.telemetry.egress.dropped',
    'd2c.telemetry.egress.invalid',
    'd2c.endpoints.egress.builtIn.events',
    'd2c.endpoints.egress.eventHubs'
)
foreach ($m in $metrics) {
    $total = az monitor metrics list --resource $hubId --metric $m --start-time $start `
        --interval PT1H --aggregation Total --query "sum(value[0].timeseries[0].data[?total != null].total)" -o tsv 2>$null
    if ([string]::IsNullOrWhiteSpace($total)) { $total = '0' }
    Write-Host ("{0,-40} {1}" -f $m, $total)
}

Write-Host ""
Write-Host "=== Routes ===" -ForegroundColor Cyan
Invoke-Az iot hub message-route list -n $HubName -g $ResourceGroup `
    --query "[].{name:name, endpoint:endpointNames[0], enabled:isEnabled}" -o table
Write-Host ""
Write-Host "=== Fallback ===" -ForegroundColor Cyan
Invoke-Az iot hub message-route fallback show -n $HubName -g $ResourceGroup `
    --query "{enabled:isEnabled, endpoint:endpointNames[0]}" -o table
