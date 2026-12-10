# Deletes everything the lab created by removing the resource group.
param([switch]$Yes)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\config.ps1"

if (-not $Yes) {
    $answer = Read-Host "Delete resource group '$ResourceGroup' and everything in it? (y/N)"
    if ($answer -notin @('y', 'Y')) { Write-Host "Cancelled."; return }
}
Invoke-Az group delete -n $ResourceGroup --yes --no-wait
if (Test-Path $EnvFile) { Remove-Item $EnvFile }
Write-Host "Deletion started for $ResourceGroup. Check progress with: az group show -n $ResourceGroup"
