![APL-1008 Active Directory Lab on Azure: PowerShell deploys DC1 and MBR1 in subnet 10.10.10.0/24, RDP from one /32 address, daily auto-shutdown](docs/images/apl1008-lab-banner.png)

# APL-1008 Active Directory Lab on Azure - Build It with PowerShell

> The exercises come from the official Microsoft Learning repository [AZ-1008 Administer Active Directory Domain Services](https://github.com/MicrosoftLearning/AZ-1008-Administer-Active-Directory-Domain-Services). This repository is the **Azure edition** of that lab, for people who do not have a Hyper-V host.

Build the practice environment for the Microsoft Applied Skills
[APL-1008: Administer Active Directory Domain Services](https://learn.microsoft.com/credentials/applied-skills/administer-active-directory-domain-services/)
in **Azure** instead of local Hyper-V, with the Azure CLI run from PowerShell.

The lab mirrors the official Microsoft Learn `LAB_01` (domain `tailwindtraders.internal`, one domain controller, one member server), with the few changes Azure requires. Once the infrastructure is up, you practise every exam task **by hand**.

> Infrastructure only. No script in this repository promotes a domain controller, joins a computer to a domain or performs any exam task. That is your job: see the [checklist](docs/apl1008-lab-checklist.md), which maps the official LAB_01 to LAB_05 to this Azure lab.

## Contents

| Path | Purpose |
| --- | --- |
| [`scripts/deploy-lab-cli.ps1`](scripts/deploy-lab-cli.ps1) | Round 1: deploys the network, the NSG and both VMs |
| [`scripts/cleanup-lab.ps1`](scripts/cleanup-lab.ps1) | Deletes the lab resource group, after a typed confirmation |
| [`docs/apl1008-lab-checklist.md`](docs/apl1008-lab-checklist.md) | Round 2: official LAB_01 to LAB_05 as a checklist, with the Azure adaptation of each lab |

## Prerequisites

| Item | Notes |
| --- | --- |
| Azure subscription | A test subscription you can spend on. Rights to create resources (Contributor or Owner on the subscription or the target resource group) |
| [Azure CLI (az)](https://learn.microsoft.com/cli/azure/install-azure-cli) | Signed in with `az login` |
| [PowerShell 7.4 or later](https://learn.microsoft.com/powershell/scripting/install/installing-powershell) | Windows, macOS or Linux |
| An RDP (Remote Desktop Protocol) client | To connect to the VMs |
| Resource provider `Microsoft.DevTestLab` | Used by VM auto-shutdown. The script registers it if needed |

## Architecture

```
  Your workstation (public IP)
          |
          |  RDP TCP 3389, allowed only from your public IP /32
          v
+------------------------------------------------------------------+
| Resource group rg-apl1008-lab (westeurope)                       |
|                                                                  |
|  NSG nsg-lab (attached to both NICs)                             |
|                                                                  |
|  VNet vnet-lab 10.10.0.0/16                                      |
|  +------------------------------------------------------------+  |
|  | Subnet snet-lab 10.10.10.0/24                              |  |
|  |                                                            |  |
|  |  TAILWIND-DC1               TAILWIND-MBR1                  |  |
|  |  10.10.10.10 (static)       10.10.10.20 (static)           |  |
|  |  DNS: Azure DNS             DNS: 10.10.10.10 only          |  |
|  |  (10.10.10.10 after         (resolves internet names       |  |
|  |   promotion, round 2)        via a forwarder on DC1)       |  |
|  +------------------------------------------------------------+  |
|                                                                  |
|  Both VMs: Windows Server 2022 Datacenter Gen2, Standard_B2s,    |
|  OS disk StandardSSD_LRS, public IP (Standard SKU),              |
|  daily auto-shutdown at 21:00 UTC                                |
+------------------------------------------------------------------+
```

## Deploy

1. Sign in and select the subscription:

   ```powershell
   az login
   az account set --subscription "<subscription name>"
   ```

2. Clone the repository and preview what the script would do (no change in Azure):

   ```powershell
   git clone https://github.com/Solisys-Cloud/apl1008-azure-ad-lab.git
   cd apl1008-azure-ad-lab
   ./scripts/deploy-lab-cli.ps1 -WhatIf
   ```

3. Deploy. The script asks you to confirm the subscription, then for the local administrator password (hidden input):

   ```powershell
   ./scripts/deploy-lab-cli.ps1
   ```

   Main parameters (all optional):

   | Parameter | Default | Notes |
   | --- | --- | --- |
   | `-ResourceGroup` | `rg-apl1008-lab` | |
   | `-Location` | `westeurope` | |
   | `-VmSize` | `Standard_B2s` | 2 vCPU, 4 GiB RAM. Use `Standard_B2ms` (8 GiB) if the VMs feel slow |
   | `-OsDiskSku` | `StandardSSD_LRS` | OS disk type (127 GiB for this image, billed as E10) |
   | `-ShutdownTimeUtc` | `2100` | **UTC**: 22:00 in Brussels in winter, 23:00 in summer |
   | `-Image` | `MicrosoftWindowsServer:WindowsServer:2022-datacenter-g2:latest` | See pitfalls before changing it |
   | `-AdminUsername` | `labadmin` | |
   | `-AdminSourceIp` | looked up with `api.ipify.org` | Public IPv4 allowed for RDP |

   The script can be run again: existing resources are skipped, and the RDP rule is updated with your current public IP (useful when your home IP changes).

4. Connect with RDP to the public IPs shown at the end, as `labadmin`, and continue with the [checklist](docs/apl1008-lab-checklist.md).

## Cost

Pay-as-you-go list prices for **westeurope**, in EUR, excluding VAT, from the [Azure Retail Prices API](https://learn.microsoft.com/rest/api/cost-management/retail-prices/azure-retail-prices) on 2026-12-05. Your prices may differ (currency, agreement, credits, region): check the [Azure pricing calculator](https://azure.microsoft.com/pricing/calculator/).

| Resource | Quantity | Unit price | When billed |
| --- | --- | --- | --- |
| VM `Standard_B2s` with Windows licence | 2 | 0.051 per hour | Only while running |
| OS disk Standard SSD E10 (127 GiB used, LRS) | 2 | 8.75 per month | Always, even when the VMs are stopped |
| Standard static public IPv4 | 2 | 0.0046 per hour (about 3.36 per month) | Always |

Example estimate, not a measured bill:

| Item | Calculation | EUR per month |
| --- | --- | --- |
| Fixed (disks and public IPs) | 2 x (8.75 + 3.36) | about 24 |
| Compute, 3 hours a day, 20 days | 60 h x 2 x 0.051 | about 6 |
| **Total** | | **about 30** |

How to keep it low:

- Auto-shutdown stops the VMs every day. When you finish early, deallocate them (a VM stopped from inside Windows is still billed):

  ```powershell
  az vm deallocate -g rg-apl1008-lab -n TAILWIND-MBR1
  az vm deallocate -g rg-apl1008-lab -n TAILWIND-DC1
  ```

- Delete the whole lab when you no longer need it: disks and public IPs keep costing money otherwise.

## Cleanup

- When you are done, delete everything:

  ```powershell
  ./scripts/cleanup-lab.ps1
  ```

  The script lists the resources and asks you to type the resource group name before it deletes anything.

## Pitfalls

| Pitfall | What to do |
| --- | --- |
| Azure rejects `Administrator` as admin user name | The lab uses `labadmin`. Where the official lab says `Administrator`, use `labadmin` (after promotion: `TAILWINDTRADERS\labadmin`) |
| Static IP set inside Windows | Never change the network adapter settings in the guest OS. Private IPs and DNS servers are set on the Azure NIC; a wrong guest setting can cut you off from the VM |
| `8.8.8.8` as secondary DNS on MBR1 | Do not add a public resolver to a domain member: it breaks domain name resolution at random. MBR1 uses `10.10.10.10` only. DC1 resolves external names (root hints by default, or a DNS forwarder to 168.63.129.16) |
| DC1 pointing to itself before promotion | DC1 keeps Azure DNS until it is a DNS server. Set its NIC DNS to `10.10.10.10` after promotion, then restart it (checklist step) |
| Functional levels (extra practice) | The official lab keeps the default levels. To practise raising them, promote DC1 at **Windows Server 2012 R2**, then raise the **domain** level first, then the **forest** level, to Windows Server 2016 |
| Windows Server 2025 image | Do not use it for this lab: a Windows Server 2025 domain controller cannot run at the 2012 R2 functional level, and new forests start at 2016 minimum ([source](https://learn.microsoft.com/windows-server/identity/ad-ds/active-directory-functional-levels)) |
| Image version deprecation | Each Windows Server 2022 marketplace version gets a deprecation date (in December 2026 the latest version was scheduled for 2027-02-01). The script checks the image and warns. If deployment fails, list versions with `az vm image list-skus -l westeurope -p MicrosoftWindowsServer -f WindowsServer -o table` |
| Auto-shutdown time zone | `az vm auto-shutdown --time` is UTC. Adjust `-ShutdownTimeUtc` for your time zone and daylight saving time |
| Auto-shutdown not visible in a portal CSV export | The schedules are hidden resources of type `Microsoft.DevTestLab/schedules`. List them with `az resource list -g rg-apl1008-lab --resource-type Microsoft.DevTestLab/schedules -o table` |
| LAB_05 "Restrict NTLM: Deny all" on the domain controllers | May block RDP by IP address from your non-domain workstation (risk not yet verified). Do it last, audit first, and keep the Run Command recovery path from the [checklist](docs/apl1008-lab-checklist.md#lab_05---configure-security-settings) at hand |
| Password on the command line | The script reads it as a secure string, but `az vm create` receives it as an argument, visible in the local process list while it runs. Acceptable for a disposable lab, not for production |

## What has been tested

- The Azure resources described here were deployed and checked in a test subscription with Azure CLI 2.92.0, using the same commands as this script, with one difference: that deployment used `Standard_B2ms`. The `Standard_B2s` default has not been deployed yet (it is available in westeurope outside availability zones 1 and 2, which this lab does not use).
- The scripts pass PSScriptAnalyzer and run with `-WhatIf`.
- This version of `deploy-lab-cli.ps1` has **not** yet been run end to end against an empty subscription. Please open an issue if something fails.
- Trusted Launch (`--security-type TrustedLaunch`) has not been evaluated for this lab.

## Roadmap

- v2: Bicep version of the same lab.
- Blog article: building and practising the APL-1008 lab in Azure.

## Disclaimer

Not affiliated with or endorsed by Microsoft. This repository is a study aid: it does not contain assessment content or answers. You are responsible for the Azure costs of the resources you deploy.

## License

[MIT](LICENSE)
