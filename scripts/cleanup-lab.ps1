#Requires -Version 7.4
<#
.SYNOPSIS
    Deletes the APL-1008 lab resource group and everything in it.

.DESCRIPTION
    Shows the current subscription and the resources in the resource group, asks you to type
    the resource group name to confirm, then deletes the resource group with the Azure CLI.
    Deletion runs in the background (--no-wait): check progress with
    az group exists --name <resource group>.

    This is irreversible: VMs, disks, public IPs and the whole Active Directory lab are lost.

.PARAMETER ResourceGroup
    Name of the resource group to delete. Default: rg-apl1008-lab.

.PARAMETER Force
    Skip the typed confirmation (PowerShell -Confirm still applies unless -Confirm:$false).

.EXAMPLE
    ./scripts/cleanup-lab.ps1

.EXAMPLE
    ./scripts/cleanup-lab.ps1 -WhatIf
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Interactive script: output is written to the console for the user.')]
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param(
    [ValidatePattern('^[-\w\._\(\)]{1,90}$')]
    [string]$ResourceGroup = 'rg-apl1008-lab',

    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not (Get-Command az -ErrorAction SilentlyContinue)) {
    throw 'Azure CLI (az) not found.'
}
$account = & az account show --query '{name:name, user:user.name}' -o json 2>$null | ConvertFrom-Json
if ($LASTEXITCODE -ne 0 -or -not $account) {
    throw 'Not signed in. Run: az login'
}
Write-Host "Subscription : $($account.name)"
Write-Host "Signed in as : $($account.user)"

$exists = (& az group exists --name $ResourceGroup) -eq 'true'
if ($LASTEXITCODE -ne 0) { throw 'az group exists failed.' }
if (-not $exists) {
    Write-Host "Resource group '$ResourceGroup' does not exist in this subscription. Nothing to delete."
    return
}

Write-Host ''
Write-Host "Resources in '$ResourceGroup':" -ForegroundColor Yellow
& az resource list --resource-group $ResourceGroup --query '[].{Name:name, ResourceType:type}' -o table
if ($LASTEXITCODE -ne 0) { throw 'az resource list failed.' }

if (-not $Force -and -not $WhatIfPreference) {
    Write-Host ''
    $typed = Read-Host "Type the resource group name '$ResourceGroup' to delete it"
    if ($typed -cne $ResourceGroup) {
        Write-Host 'Name does not match. Aborted, nothing deleted.'
        return
    }
}

if ($PSCmdlet.ShouldProcess("$ResourceGroup (subscription '$($account.name)')", 'Delete resource group and all its resources')) {
    & az group delete --name $ResourceGroup --yes --no-wait
    if ($LASTEXITCODE -ne 0) { throw 'az group delete failed.' }
    Write-Host "Deletion started. Check with: az group exists --name $ResourceGroup" -ForegroundColor Green
}
