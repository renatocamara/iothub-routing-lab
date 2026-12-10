# Scenario 2: routing fields sent in the message BODY instead of application properties.
#
# The lab routes query application properties (ObjectType = '...'). A device that puts those
# fields only in the JSON body will not match them. Routes can query the body with $body.<field>,
# but only when the message has contentType=application/json and a UTF contentEncoding.
#
# Steps run by this script:
#   1. Adds a body based route: $body.ObjectType = 'NewEventMessage' ... -> ep-listener
#   2. Sends NewEventMessage v1 with fields in the body, WITHOUT content type/encoding (body-plain)
#   3. Sends the same message WITH application/json + utf-8 (body-json)
# -Revert removes the body based route.
param([switch]$Revert)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\config.ps1"

$routeName = 'route-body-newevent-v1-to-listener'

if ($Revert) {
    Invoke-Az iot hub message-route delete -n $HubName -g $ResourceGroup --route-name $routeName --yes -o none
    Write-Host "Removed $routeName."
    return
}

$existing = az iot hub message-route list -n $HubName -g $ResourceGroup --query "[?name=='$routeName'].name" -o tsv
if (-not $existing) {
    # Backtick keeps PowerShell from expanding $body.
    $condition = "`$body.ObjectType = 'NewEventMessage' AND `$body.ObjectVersion = '1' AND `$body.SystemGuid = '$SystemGuidTarget'"
    Write-Host "Adding route $routeName"
    Write-Host "  condition: $condition"
    Invoke-Az iot hub message-route create -n $HubName -g $ResourceGroup --route-name $routeName `
        --endpoint-name $EndpointListener --source-type devicemessages --condition $condition --enabled true -o none
}

Write-Host "Start the consumer in another terminal first:" -ForegroundColor Yellow
Write-Host "  python src/consume.py --endpoint all --seconds 120"
Read-Host "Press Enter when the consumer is listening"

$sender = Join-Path $RepoRoot 'src/send_messages.py'

Write-Host "`n[1/2] Body only, no contentType/contentEncoding (body-plain)" -ForegroundColor Cyan
python $sender --mode body-plain --object-type NewEventMessage --version 1 --guid target
Write-Host "Expected: NOT on [listener]. The body query cannot be evaluated, so the message is treated as"
Write-Host "unmatched and should land on [builtin] through fallback (fields=body, ct=-)."

Start-Sleep -Seconds 3

Write-Host "`n[2/2] Body with contentType=application/json and contentEncoding=utf-8 (body-json)" -ForegroundColor Cyan
python $sender --mode body-json --object-type NewEventMessage --version 1 --guid target
Write-Host "Expected: on [listener] (fields=body, ct=application/json), matched by the `$body route."
Write-Host "`nTip: enable the 'routes' resource log category to see RouteEvaluationError / UndefinedRouteEvaluation for step 1."
