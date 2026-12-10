# Shared settings for every lab script. Dot-source it: . "$PSScriptRoot\config.ps1"
# Override any value by setting an environment variable with the same name before running.

function Get-Setting([string]$Name, [string]$Default) {
    $value = [Environment]::GetEnvironmentVariable($Name)
    if ([string]::IsNullOrWhiteSpace($value)) { return $Default } else { return $value }
}

# A short suffix keeps globally unique names (IoT Hub, Event Hubs namespace) from colliding.
# Set LAB_SUFFIX once and reuse it, otherwise later scripts cannot find your resources.
$Suffix = Get-Setting 'LAB_SUFFIX' ''
if ([string]::IsNullOrWhiteSpace($Suffix)) {
    throw "Set LAB_SUFFIX first, for example: `$env:LAB_SUFFIX = 'rc01'  (lowercase letters and digits, 3 to 8 chars)"
}

$Location        = Get-Setting 'LAB_LOCATION'  'eastus'
$ResourceGroup   = Get-Setting 'LAB_RG'        "rg-iothub-routing-lab-$Suffix"
$HubName         = Get-Setting 'LAB_HUB'       "iothub-routing-lab-$Suffix"
# F1 (Free) is enough for this lab. Only one Free hub is allowed per subscription; use S1 if you already have one.
$HubSku          = Get-Setting 'LAB_HUB_SKU'   'F1'
$DeviceId        = Get-Setting 'LAB_DEVICE'    'sim-device-01'

$EhNamespace     = Get-Setting 'LAB_EH_NS'     "ehns-routing-lab-$Suffix"
$EhListener      = 'listener'          # plays the role of the custom "listener" endpoint
$EhHotPath       = 'hotpath'           # plays the role of the custom "hot path" endpoint

$EndpointListener = 'ep-listener'
$EndpointHotPath  = 'ep-hotpath'

# Placeholder SystemGuid values. These are NOT real customer identifiers.
# TARGET is the GUID the custom routes filter on. OTHER simulates a different system.
$SystemGuidTarget = Get-Setting 'LAB_SYSTEM_GUID'       '11111111-2222-3333-4444-555555555555'
$SystemGuidOther  = Get-Setting 'LAB_SYSTEM_GUID_OTHER' 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'

$RepoRoot = Split-Path -Parent $PSScriptRoot
$EnvFile  = Join-Path $RepoRoot '.env'

function Invoke-Az {
    # Runs az and stops the script on failure, so a half-built lab is obvious.
    & az @args
    if ($LASTEXITCODE -ne 0) { throw "az $($args -join ' ') failed with exit code $LASTEXITCODE" }
}
