# Scenario 1: messages that match a custom route no longer reach the built-in "events" endpoint.
#
# Default run: sends the MIX set (routing fields as application properties).
#   Expected: matched messages show up ONLY on listener/hotpath. Built-in events only gets
#   the messages that matched no route (through the fallback route).
#
# -UseCli    sends NewEventMessage v1 with "az iot device simulate" instead of the Python device.
# -ApplyFix  enables an explicit route to "events" for HistoryUpdateMessage v1 and NewEventMessage v1,
#            so those messages are delivered to BOTH the custom endpoint and events.
# -Revert    disables those routes again (back to the original layout).
param([switch]$UseCli, [switch]$ApplyFix, [switch]$Revert)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\config.ps1"

$fixRoutes = @('route-historyupdate-v1-to-events', 'route-newevent-v1-to-events')

if ($ApplyFix -or $Revert) {
    $enabled = if ($ApplyFix) { 'true' } else { 'false' }
    foreach ($r in $fixRoutes) {
        Write-Host "Setting $r enabled=$enabled"
        Invoke-Az iot hub message-route update -n $HubName -g $ResourceGroup --route-name $r --enabled $enabled -o none
    }
    Write-Host "Done. Run the scenario again (without switches) and compare the consumer output."
    return
}

Write-Host "Start the consumer in another terminal first:" -ForegroundColor Yellow
Write-Host "  python src/consume.py --endpoint all --seconds 120"
Read-Host "Press Enter when the consumer is listening"

if ($UseCli) {
    # az iot device simulate sets contentType application/json and utf-8 by default.
    # Plain text body on purpose: passing JSON with quotes to az.cmd from PowerShell is error prone.
    Invoke-Az iot device simulate -n $HubName -d $DeviceId --msg-count 3 --msg-interval 1 `
        --data 'sent by az iot device simulate' `
        --properties "ObjectType=NewEventMessage;ObjectVersion=1;SystemGuid=$SystemGuidTarget;LabMode=cli"
    Write-Host "Expected: 3 messages on [listener], none on [builtin]." -ForegroundColor Green
} else {
    python (Join-Path $RepoRoot 'src/send_messages.py') --preset mix --mode props
    if ($LASTEXITCODE -ne 0) { throw "sender failed" }
    Write-Host ""
    Write-Host "Expected in the consumer:" -ForegroundColor Green
    Write-Host "  [listener] HistoryUpdateMessage v1 and NewEventMessage v1 (target GUID)"
    Write-Host "  [hotpath]  HeartbeatRequest (target GUID)"
    Write-Host "  [builtin]  the other 4 messages only, delivered by the fallback route"
    Write-Host "With -ApplyFix, the two listener messages also appear on [builtin]."
}
