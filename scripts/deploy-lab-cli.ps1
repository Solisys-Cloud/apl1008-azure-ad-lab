#Requires -Version 7.4
<#
.SYNOPSIS
    Deploys the Azure infrastructure for an APL-1008 (Active Directory Domain Services) practice lab.

.DESCRIPTION
    Builds an Azure equivalent of the Microsoft Learn LAB_01 environment (domain
    tailwindtraders.internal) with the Azure CLI, run from PowerShell:

      - Resource group, virtual network vnet-lab (10.10.0.0/16), subnet snet-lab (10.10.10.0/24)
      - Network security group nsg-lab with one inbound rule: RDP (TCP 3389) from your public IP /32 only
      - TAILWIND-DC1  (static private IP 10.10.10.10)
      - TAILWIND-MBR1 (static private IP 10.10.10.20, DNS server 10.10.10.10 only)
      - Daily auto-shutdown on both VMs (time is UTC)

    Infrastructure only. The script does NOT promote DC1, join MBR1 to a domain or perform any
    exam task. Those steps are manual: see docs/apl1008-lab-checklist.md.

    The script is idempotent where reasonable: existing resources are detected and skipped,
    the RDP rule is updated with your current public IP, DNS and auto-shutdown are re-applied.

.PARAMETER ResourceGroup
    Name of the resource group. Default: rg-apl1008-lab.

.PARAMETER Location
    Azure region. Default: westeurope.

.PARAMETER VmSize
    VM size for both VMs. Default: Standard_B2s (2 vCPU, 4 GiB RAM), enough for this lab.

.PARAMETER OsDiskSku
    Storage SKU of the OS disks. Default: StandardSSD_LRS (cheaper than Premium SSD, fine for a lab).

.PARAMETER ShutdownTimeUtc
    Daily auto-shutdown time, HHmm, in UTC (Coordinated Universal Time).
    Default: 2100 (22:00 in Brussels in winter, 23:00 in summer).

.PARAMETER Image
    Marketplace image URN. Default: Windows Server 2022 Datacenter Gen2.
    Do not use Windows Server 2025: a Windows Server 2025 domain controller cannot run at the
    Windows Server 2012 R2 functional level used by this lab.

.PARAMETER AdminUsername
    Local administrator account name. Default: labadmin. Azure rejects "Administrator".

.PARAMETER AdminSourceIp
    Public IPv4 address allowed to connect over RDP. If omitted, it is looked up with
    https://api.ipify.org.

.PARAMETER Force
    Skip the interactive subscription confirmation.

.EXAMPLE
    ./scripts/deploy-lab-cli.ps1

.EXAMPLE
    ./scripts/deploy-lab-cli.ps1 -Location northeurope -ShutdownTimeUtc 1900 -WhatIf

.NOTES
    Requires Azure CLI (az) signed in with rights to create resources in the target subscription.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Interactive script: progress is written to the console for the user.')]
[CmdletBinding(SupportsShouldProcess)]
param(
    [ValidatePattern('^[-\w\._\(\)]{1,90}$')]
    [string]$ResourceGroup = 'rg-apl1008-lab',

    [ValidateNotNullOrEmpty()]
    [string]$Location = 'westeurope',

    [ValidateNotNullOrEmpty()]
    [string]$VmSize = 'Standard_B2s',

    [ValidateSet('Standard_LRS', 'StandardSSD_LRS', 'Premium_LRS', 'StandardSSD_ZRS', 'Premium_ZRS')]
    [string]$OsDiskSku = 'StandardSSD_LRS',

    [ValidatePattern('^([01]\d|2[0-3])[0-5]\d$')]
    [string]$ShutdownTimeUtc = '2100',

    [ValidateNotNullOrEmpty()]
    [string]$Image = 'MicrosoftWindowsServer:WindowsServer:2022-datacenter-g2:latest',

    [ValidateScript({ $_ -notin @('administrator', 'admin', 'root', 'guest') })]
    [string]$AdminUsername = 'labadmin',

    [ValidateScript({ $_ -as [ipaddress] -and ([ipaddress]$_).AddressFamily -eq 'InterNetwork' })]
    [string]$AdminSourceIp,

    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------------------
# Lab layout (matches Microsoft Learn LAB_01, adapted to Azure)
# ---------------------------------------------------------------------------
$VnetName       = 'vnet-lab'
$VnetPrefix     = '10.10.0.0/16'
$SubnetName     = 'snet-lab'
$SubnetPrefix   = '10.10.10.0/24'
$NsgName        = 'nsg-lab'
$RdpRuleName    = 'Allow-RDP-AdminIP'
$DcIp           = '10.10.10.10'
$Vms = @(
    [pscustomobject]@{ Name = 'TAILWIND-DC1';  Ip = $DcIp }
    [pscustomobject]@{ Name = 'TAILWIND-MBR1'; Ip = '10.10.10.20' }
)

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
function Invoke-Az {
    <# Runs az with the given arguments and throws if it fails. Returns stdout. #>
    param([Parameter(Mandatory)][string[]]$Arguments)
    $output = & az @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "az $($Arguments[0..1] -join ' ') failed with exit code $LASTEXITCODE."
    }
    return $output
}

function Write-Step {
    param([Parameter(Mandatory)][string]$Message)
    Write-Host ''
    Write-Host "==> $Message" -ForegroundColor Cyan
}

function Test-AzurePassword {
    <# Azure VM password rules: 12-123 characters and at least 3 of 4 character classes. #>
    param([Parameter(Mandatory)][securestring]$Password)
    $plain = ConvertFrom-SecureString -SecureString $Password -AsPlainText
    try {
        if ($plain.Length -lt 12 -or $plain.Length -gt 123) { return $false }
        $classes = 0
        if ($plain -cmatch '[a-z]') { $classes++ }
        if ($plain -cmatch '[A-Z]') { $classes++ }
        if ($plain -match '\d') { $classes++ }
        if ($plain -match '[^a-zA-Z0-9]') { $classes++ }
        return ($classes -ge 3)
    }
    finally {
        $plain = $null
    }
}

# ---------------------------------------------------------------------------
# 1. Pre-flight checks (read only)
# ---------------------------------------------------------------------------
Write-Step 'Checking Azure CLI and sign-in'
if (-not (Get-Command az -ErrorAction SilentlyContinue)) {
    throw 'Azure CLI (az) not found. Install it: https://learn.microsoft.com/cli/azure/install-azure-cli'
}
$account = & az account show --query '{name:name, user:user.name}' -o json 2>$null | ConvertFrom-Json
if ($LASTEXITCODE -ne 0 -or -not $account) {
    throw 'Not signed in. Run: az login'
}
Write-Host "Subscription : $($account.name)"
Write-Host "Signed in as : $($account.user)"

if (-not $Force -and -not $WhatIfPreference) {
    $answer = Read-Host "Deploy the lab into subscription '$($account.name)'? (Y/N)"
    if ($answer -notmatch '^[Yy]$') {
        Write-Host 'Aborted. Select another subscription with: az account set --subscription "<name>"'
        return
    }
}

Write-Step "Checking image $Image"
$imageInfo = & az vm image show --location $Location --urn $Image --query '{version:name, state:imageDeprecationStatus.imageState, date:imageDeprecationStatus.scheduledDeprecationTime}' -o json 2>$null | ConvertFrom-Json
if ($LASTEXITCODE -ne 0 -or -not $imageInfo) {
    throw "Image $Image not found in $Location. List SKUs with: az vm image list-skus -l $Location -p MicrosoftWindowsServer -f WindowsServer -o table"
}
Write-Host "Image version: $($imageInfo.version), state: $($imageInfo.state)"
if ($imageInfo.state -and $imageInfo.state -ne 'Active') {
    Write-Warning "This image version is '$($imageInfo.state)' (date: $($imageInfo.date)). It still deploys today; check for a newer version before that date."
}

Write-Step 'Resolving the public IP allowed for RDP'
if (-not $AdminSourceIp) {
    $AdminSourceIp = (Invoke-RestMethod -Uri 'https://api.ipify.org' -TimeoutSec 15).ToString().Trim()
    if (-not ($AdminSourceIp -as [ipaddress])) {
        throw "Could not resolve a valid public IPv4 address. Pass it with -AdminSourceIp."
    }
}
Write-Host "RDP will be allowed from: $AdminSourceIp/32"

Write-Step 'Checking resource provider Microsoft.DevTestLab (used by auto-shutdown)'
$providerState = Invoke-Az @('provider', 'show', '--namespace', 'Microsoft.DevTestLab', '--query', 'registrationState', '-o', 'tsv')
Write-Host "Microsoft.DevTestLab: $providerState"
if ($providerState -ne 'Registered' -and $PSCmdlet.ShouldProcess('Microsoft.DevTestLab', 'Register resource provider')) {
    Invoke-Az @('provider', 'register', '--namespace', 'Microsoft.DevTestLab', '--wait') | Out-Null
}

# ---------------------------------------------------------------------------
# 2. Resource group, network, NSG
# ---------------------------------------------------------------------------
Write-Step "Resource group $ResourceGroup ($Location)"
$rgExists = (Invoke-Az @('group', 'exists', '--name', $ResourceGroup)) -eq 'true'
if ($rgExists) {
    Write-Host 'Already exists.'
}
elseif ($PSCmdlet.ShouldProcess($ResourceGroup, 'Create resource group')) {
    Invoke-Az @('group', 'create', '--name', $ResourceGroup, '--location', $Location, '-o', 'none')
}

# Read-only listing helper: returns an empty list when the resource group does not exist yet.
function Get-ResourceName {
    param([string[]]$ListArguments, [string]$Name)
    if (-not $rgExists) { return $null }
    Invoke-Az ($ListArguments + @('--resource-group', $ResourceGroup, '--query', "[?name=='$Name'].name", '-o', 'tsv'))
}

Write-Step "Virtual network $VnetName ($VnetPrefix), subnet $SubnetName ($SubnetPrefix)"
if (Get-ResourceName -ListArguments @('network', 'vnet', 'list') -Name $VnetName) {
    Write-Host 'Already exists.'
}
elseif ($PSCmdlet.ShouldProcess($VnetName, 'Create virtual network and subnet')) {
    Invoke-Az @('network', 'vnet', 'create', '--resource-group', $ResourceGroup, '--name', $VnetName,
        '--address-prefixes', $VnetPrefix, '--subnet-name', $SubnetName, '--subnet-prefixes', $SubnetPrefix, '-o', 'none')
}

Write-Step "Network security group $NsgName"
$nsgExists = [bool](Get-ResourceName -ListArguments @('network', 'nsg', 'list') -Name $NsgName)
if ($nsgExists) {
    Write-Host 'Already exists.'
}
elseif ($PSCmdlet.ShouldProcess($NsgName, 'Create network security group')) {
    Invoke-Az @('network', 'nsg', 'create', '--resource-group', $ResourceGroup, '--name', $NsgName, '-o', 'none')
}

Write-Step "NSG rule ${RdpRuleName}: TCP 3389 from $AdminSourceIp/32"
$ruleExists = $false
if ($nsgExists) {
    $ruleExists = [bool](Invoke-Az @('network', 'nsg', 'rule', 'list', '--resource-group', $ResourceGroup,
            '--nsg-name', $NsgName, '--query', "[?name=='$RdpRuleName'].name", '-o', 'tsv'))
}
$ruleAction = if ($ruleExists) { 'update' } else { 'create' }
if ($PSCmdlet.ShouldProcess("$NsgName/$RdpRuleName", "RDP rule ($ruleAction) from $AdminSourceIp/32")) {
    $ruleArgs = @('network', 'nsg', 'rule', $ruleAction, '--resource-group', $ResourceGroup, '--nsg-name', $NsgName,
        '--name', $RdpRuleName, '--priority', '100', '--direction', 'Inbound', '--access', 'Allow', '--protocol', 'Tcp',
        '--source-address-prefixes', "$AdminSourceIp/32", '--destination-port-ranges', '3389', '-o', 'none')
    Invoke-Az $ruleArgs
}

# ---------------------------------------------------------------------------
# 3. Virtual machines (static private IPs are set on the Azure NIC, never in the guest OS)
# ---------------------------------------------------------------------------
$existingVms = @()
if ($rgExists) {
    $existingVms = @(Invoke-Az @('vm', 'list', '--resource-group', $ResourceGroup, '--query', '[].name', '-o', 'tsv'))
}
$vmsToCreate = @($Vms | Where-Object { $_.Name -notin $existingVms })

$adminPassword = $null
if ($vmsToCreate.Count -gt 0 -and -not $WhatIfPreference) {
    Write-Step "Local administrator password for $AdminUsername"
    Write-Host 'Azure rules: 12 to 123 characters, at least 3 of: lowercase, uppercase, digit, symbol.'
    do {
        $adminPassword = Read-Host -Prompt 'Password' -AsSecureString
        $valid = Test-AzurePassword -Password $adminPassword
        if (-not $valid) { Write-Warning 'Password does not meet Azure complexity rules. Try again.' }
    } until ($valid)
}

foreach ($vm in $Vms) {
    Write-Step "VM $($vm.Name) ($VmSize, OS disk $OsDiskSku, private IP $($vm.Ip))"
    if ($vm.Name -in $existingVms) {
        Write-Host 'Already exists. Skipped.'
        continue
    }
    if ($PSCmdlet.ShouldProcess($vm.Name, "Create VM ($Image, $VmSize, OS disk $OsDiskSku, $($vm.Ip))")) {
        # The password is converted to plain text only for this call. Note: it is visible in the
        # local process list while az runs. Acceptable for a disposable lab, not for production.
        $plain = ConvertFrom-SecureString -SecureString $adminPassword -AsPlainText
        try {
            Invoke-Az @('vm', 'create', '--resource-group', $ResourceGroup, '--name', $vm.Name, '--computer-name', $vm.Name,
                '--image', $Image, '--size', $VmSize, '--storage-sku', $OsDiskSku, '--vnet-name', $VnetName, '--subnet', $SubnetName,
                '--private-ip-address', $vm.Ip, '--nsg', $NsgName, '--public-ip-sku', 'Standard',
                '--admin-username', $AdminUsername, '--admin-password', $plain, '-o', 'none')
        }
        finally {
            $plain = $null
        }
    }
}
$adminPassword = $null

# ---------------------------------------------------------------------------
# 4. Auto-shutdown (Microsoft.DevTestLab/schedules). --time is UTC.
# ---------------------------------------------------------------------------
foreach ($vm in $Vms) {
    Write-Step "Auto-shutdown $($vm.Name) at $ShutdownTimeUtc UTC"
    if ($PSCmdlet.ShouldProcess($vm.Name, "Set daily auto-shutdown at $ShutdownTimeUtc UTC")) {
        Invoke-Az @('vm', 'auto-shutdown', '--resource-group', $ResourceGroup, '--name', $vm.Name, '--time', $ShutdownTimeUtc, '-o', 'none')
    }
}

# ---------------------------------------------------------------------------
# 5. DNS on the MBR1 NIC: 10.10.10.10 only (no public resolver).
#    External names will resolve through a DNS forwarder on DC1 (manual, round 2).
#    DC1 keeps Azure DNS for now: it needs internet name resolution until it is promoted.
#    Setting DC1 DNS to 10.10.10.10 is a manual step after promotion (see the checklist).
# ---------------------------------------------------------------------------
Write-Step "DNS server on TAILWIND-MBR1 NIC: $DcIp only"
if ('TAILWIND-MBR1' -in $existingVms -or -not $WhatIfPreference) {
    $nicId = Invoke-Az @('vm', 'show', '--resource-group', $ResourceGroup, '--name', 'TAILWIND-MBR1',
        '--query', 'networkProfile.networkInterfaces[0].id', '-o', 'tsv')
    $currentDns = @(Invoke-Az @('network', 'nic', 'show', '--ids', $nicId, '--query', 'dnsSettings.dnsServers', '-o', 'tsv'))
    if ($currentDns.Count -eq 1 -and $currentDns[0] -eq $DcIp) {
        Write-Host 'Already set. No restart needed.'
    }
    elseif ($PSCmdlet.ShouldProcess('TAILWIND-MBR1', "Set NIC DNS to $DcIp and restart the VM")) {
        Invoke-Az @('network', 'nic', 'update', '--ids', $nicId, '--dns-servers', $DcIp, '-o', 'none')
        # A restart makes the guest pick up the new DNS server from Azure DHCP.
        Invoke-Az @('vm', 'restart', '--resource-group', $ResourceGroup, '--name', 'TAILWIND-MBR1', '-o', 'none')
    }
}
else {
    Write-Host "What if: TAILWIND-MBR1 does not exist yet; its NIC DNS would be set to $DcIp and the VM restarted."
}

# ---------------------------------------------------------------------------
# 6. Summary
# ---------------------------------------------------------------------------
if (-not $WhatIfPreference) {
    Write-Step 'Deployed VMs'
    Invoke-Az @('vm', 'list-ip-addresses', '--resource-group', $ResourceGroup, '-o', 'table')
}

Write-Host ''
if ($WhatIfPreference) {
    Write-Host 'What if: no change was made in Azure.' -ForegroundColor Yellow
    return
}
Write-Host 'Infrastructure ready. Next: follow docs/apl1008-lab-checklist.md (manual tasks).' -ForegroundColor Green
Write-Host "Connect with RDP to the public IPs above as $AdminUsername."
Write-Host "Cleanup when done: ./scripts/cleanup-lab.ps1 -ResourceGroup $ResourceGroup"
