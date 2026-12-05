# APL-1008 Lab Checklist - Round 2 (manual tasks)

Round 1 (the Azure infrastructure) is built by `scripts/deploy-lab-cli.ps1`.
Round 2 is everything below. Do it **by hand**, in the GUI first, then again with PowerShell if you want extra practice. Nothing in this repository automates these tasks.

This list is based on the public objectives of the
[Microsoft Applied Skills: Administer Active Directory Domain Services](https://learn.microsoft.com/credentials/applied-skills/administer-active-directory-domain-services/)
credential and the Microsoft Learn
[guided project](https://learn.microsoft.com/training/modules/guided-project-administer-active-directory-domain-services/):
domain controller operations, user management, password policies and security settings.
It is not the official assessment and does not contain its answers.

Conventions:

- **DC1** = `TAILWIND-DC1` (10.10.10.10), **MBR1** = `TAILWIND-MBR1` (10.10.10.20).
- Domain: `tailwindtraders.internal`, NetBIOS name `TAILWINDTRADERS`.
- Sign in with the local account you created at deployment (`labadmin` by default). After promotion it becomes `TAILWINDTRADERS\labadmin`.
- Each task has a **Verify** line: check the result yourself before ticking the box.

---

## 1. Build the domain

- [ ] **Install AD DS and promote DC1** as the first domain controller of a new forest `tailwindtraders.internal`, with forest and domain functional levels set to **Windows Server 2012 R2**. Keep DNS server and Global Catalog selected.
  - Verify: `Get-ADDomain` and `Get-ADForest` return `Windows2012R2Domain` / `Windows2012R2Forest`.
- [ ] **Point DC1 to itself for DNS**, from Azure, not inside Windows. Run from your workstation, then restart DC1:

  ```powershell
  az network nic update -g rg-apl1008-lab -n TAILWIND-DC1VMNic --dns-servers 10.10.10.10
  az vm restart -g rg-apl1008-lab -n TAILWIND-DC1
  ```

  - Verify: on DC1, `Get-DnsClientServerAddress` shows `10.10.10.10` only, and `nslookup -type=SRV _ldap._tcp.dc._msdcs.tailwindtraders.internal` returns DC1.
- [ ] **Configure a DNS forwarder** on DC1 so domain members can resolve internet names (Azure DNS `168.63.129.16` is a common choice in Azure).
  - Verify: from MBR1, `Resolve-DnsName learn.microsoft.com` succeeds.
- [ ] **Join MBR1 to the domain** `tailwindtraders.internal` and restart it.
  - Verify: `Get-ADComputer TAILWIND-MBR1` on DC1, and you can sign in to MBR1 as `TAILWINDTRADERS\labadmin`.

## 2. Domain controller operations

- [ ] **Raise the domain functional level** to Windows Server 2016, **then the forest functional level** to Windows Server 2016 (domain first).
  - Verify: `(Get-ADDomain).DomainMode` and `(Get-ADForest).ForestMode` show Windows 2016.
- [ ] **Identify the FSMO (Flexible Single Master Operations) role holders** with the GUI and with `netdom query fsmo`. Know which roles are forest-wide and which are domain-wide, and how to transfer or seize one.
  - Verify: you can name the 5 roles and the console used to see each one.
- [ ] **Create AD sites and subnets**: at least one extra site, the subnet `10.10.10.0/24` associated with the site that contains DC1, and a site link.
  - Verify: `Get-ADReplicationSite -Filter *` and `Get-ADReplicationSubnet -Filter *`.
- [ ] **Enable the Active Directory Recycle Bin**, delete a test object, restore it.
  - Verify: the restored object keeps its group memberships.

## 3. Users, groups and service accounts

- [ ] **Create OUs, users and groups** for a small department structure (GUI and PowerShell).
  - Verify: `Get-ADUser -Filter * -SearchBase "OU=..."`.
- [ ] **Create a group Managed Service Account (gMSA)**: create the KDS (Key Distribution Service) root key if it does not exist, create the gMSA, allow MBR1 to retrieve its password, install it on MBR1.
  - Verify: on MBR1, `Test-ADServiceAccount <name>` returns `True`.
- [ ] **Delegate control** on an OU to a group (for example: reset passwords, manage users).
  - Verify: a member of that group can do only the delegated task.

## 4. Password policies

- [ ] **Edit the domain password and account lockout policy** in the Default Domain Policy GPO (Group Policy Object).
  - Verify: `Get-ADDefaultDomainPasswordPolicy`.
- [ ] **Create a Fine-Grained Password Policy (FGPP)** (Password Settings Object) and apply it to a global security group.
  - Verify: `Get-ADUserResultantPasswordPolicy <user>` returns the FGPP for a member of the group.

## 5. Group Policy and security settings

- [ ] **Create and link a GPO** to an OU, then check how it applies (inheritance, enforcement, security filtering).
  - Verify: on MBR1, `gpresult /r` or `gpresult /h report.html`.
- [ ] **Add privileged accounts to Protected Users** and understand what it changes (no NTLM, no delegation, no cached credentials, Kerberos restrictions).
  - Verify: `Get-ADGroupMember "Protected Users"`.
- [ ] **Configure Advanced Audit Policy** in a GPO linked to the Domain Controllers OU (for example: account logon, account management, directory service changes).
  - Verify: on DC1, `auditpol /get /category:*` and the matching events in the Security log.

---

## Before you stop for the day

- [ ] The VMs shut down automatically at the configured UTC time, but they still cost storage. Deallocate them if you stop early:

  ```powershell
  az vm deallocate -g rg-apl1008-lab -n TAILWIND-MBR1
  az vm deallocate -g rg-apl1008-lab -n TAILWIND-DC1
  ```

- [ ] When you are done with the lab: `./scripts/cleanup-lab.ps1`.

## Useful Microsoft Learn references

- [AD DS functional levels](https://learn.microsoft.com/windows-server/identity/ad-ds/active-directory-functional-levels)
- [Raise domain and forest functional levels](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/raise-domain-forest-functional-levels)
- [Group Managed Service Accounts overview](https://learn.microsoft.com/windows-server/identity/ad-ds/manage/group-managed-service-accounts/group-managed-service-accounts/group-managed-service-accounts-overview)
- [Protected Users security group](https://learn.microsoft.com/windows-server/security/credentials-protection-and-management/protected-users-security-group)
- [Fine-grained password policies](https://learn.microsoft.com/windows-server/identity/ad-ds/get-started/adac/fine-grained-password-policies)
- [Active Directory Recycle Bin](https://learn.microsoft.com/windows-server/identity/ad-ds/get-started/adac/active-directory-recycle-bin)
- [Advanced security audit policy settings](https://learn.microsoft.com/windows/security/threat-protection/auditing/advanced-security-audit-policy-settings)
