# APL-1008 Lab Checklist - Official Labs Mapped to Azure

This checklist follows the five official exercises of the Microsoft Learning repository
[AZ-1008 Administer Active Directory Domain Services](https://github.com/MicrosoftLearning/AZ-1008-Administer-Active-Directory-Domain-Services),
which prepare you for the Microsoft Applied Skills credential
[Administer Active Directory Domain Services](https://learn.microsoft.com/credentials/applied-skills/administer-active-directory-domain-services/).

For each lab you get the link to the official instructions, a short summary of the tasks in our own words, and an **Azure adaptation** note. Follow the official instructions for the click-by-click steps; use this page to know what changes in Azure. Nothing here is automated: do every task by hand.

Items marked **[Extra]** are not in the official labs. They are optional practice that fits this Azure lab.

## Before you start

| Topic | In this Azure lab |
| --- | --- |
| Infrastructure | Built by `scripts/deploy-lab-cli.ps1`: TAILWIND-DC1 `10.10.10.10`, TAILWIND-MBR1 `10.10.10.20`, subnet `10.10.10.0/24` |
| Sign-in account (all labs) | Where the official labs say `Administrator`, use **`labadmin`** before the domain exists and **`TAILWINDTRADERS\labadmin`** after. Azure does not allow `Administrator` as the admin user name |
| Passwords | The official labs use a published demo password. Use your own strong passwords here, because the VMs have public IPs |
| Network settings | **Never change IP or DNS settings inside Windows.** Private IPs and DNS servers are set on the Azure NIC. A wrong setting inside the guest can cut you off from the VM |
| Connecting | RDP to each VM's public IP from the admin IP allowed by the NSG |

---

## LAB_01 - Prepare

Official instructions: [LAB_01_prepare.md](https://github.com/MicrosoftLearning/AZ-1008-Administer-Active-Directory-Domain-Services/blob/master/Instructions/Labs/LAB_01_prepare.md)

In the official lab you build a Hyper-V host, create two Windows Server 2022 VMs from an evaluation ISO, set their IP and DNS settings inside Windows, rename them, promote the first one to a new forest and join the second one to the domain.

- [ ] Infrastructure: both VMs, network and names. **Already done by `deploy-lab-cli.ps1`**, skip the Hyper-V, ISO, IP and rename steps.
- [ ] Install the AD DS role on TAILWIND-DC1.
- [ ] Promote TAILWIND-DC1: new forest `tailwindtraders.internal`, DNS server and Global Catalog kept, your own DSRM (Directory Services Restore Mode) password.
  - **[Extra]** On the Domain Controller Options page, set the forest and domain functional levels to **Windows Server 2012 R2** instead of the default, so you can practise raising them later (see the extras at the end).
- [ ] After the restart, point DC1 to itself for DNS, from Azure, then restart it:

  ```powershell
  az network nic update -g rg-apl1008-lab -n TAILWIND-DC1VMNic --dns-servers 10.10.10.10
  az vm restart -g rg-apl1008-lab -n TAILWIND-DC1
  ```

- [ ] **[Extra]** Configure a DNS forwarder on DC1 to the Azure DNS address `168.63.129.16` (DNS Manager, server properties, Forwarders tab).
- [ ] Join TAILWIND-MBR1 to the domain `TAILWINDTRADERS` with `TAILWINDTRADERS\labadmin`, then restart it.
- [ ] Verify: `Get-ADDomain` on DC1, `Get-ADComputer TAILWIND-MBR1`, sign-in to MBR1 as `TAILWINDTRADERS\labadmin`, and from MBR1 `Resolve-DnsName learn.microsoft.com`.

**Azure adaptation**

- This repository replaces the whole Hyper-V setup. The VMs use the Windows Server 2022 Datacenter marketplace image instead of the Standard evaluation ISO.
- The official lab sets static IPs, a gateway and public DNS servers (`1.1.1.1`, `8.8.8.8`) inside Windows. **Do not do this in Azure.** The static IPs are already set on the Azure NICs, and MBR1 already uses `10.10.10.10` only. External names are resolved by DC1 (root hints by default, or the DNS forwarder extra), never by a public DNS server on a domain member.
- The promotion wizard warns that the server has a dynamically assigned IP address. In Azure this is expected: the address is reserved on the NIC. Continue.

---

## LAB_02 - Configure domain controller operations

Official instructions: [LAB_02_exercise_configure_domain_controller_operations.md](https://github.com/MicrosoftLearning/AZ-1008-Administer-Active-Directory-Domain-Services/blob/master/Instructions/Labs/LAB_02_exercise_configure_domain_controller_operations.md)

You turn the member server into a second domain controller, move one FSMO (Flexible Single Master Operations) role to it, and create a new AD site with a subnet.

- [ ] Install AD DS on TAILWIND-MBR1 and promote it as an additional domain controller in `tailwindtraders.internal` (authenticate as `TAILWINDTRADERS\labadmin`).
- [ ] Transfer the RID (Relative ID) master role from TAILWIND-DC1 to TAILWIND-MBR1.
- [ ] Create the site `Sydney`, linked to the default site link, and the subnet `172.16.1.0/24` associated with it.
- [ ] Verify: `netdom query fsmo`, `Get-ADDomainController -Filter *`, `Get-ADReplicationSubnet -Filter *`.

**Azure adaptation**

- MBR1 becomes a domain controller. Its NIC DNS server is already `10.10.10.10`, which is correct: nothing to change in Azure or in Windows.
- The Sydney subnet `172.16.1.0/24` exists **only in Active Directory**. Do not create any VNet, subnet or route in Azure for it.
- From now on, the "Default Domain Controllers Policy" applies to **both** VMs. This matters for LAB_05.

---

## LAB_03 - Configure user management operations

Official instructions: [LAB_03_exercise_configure_user_management_operations.md](https://github.com/MicrosoftLearning/AZ-1008-Administer-Active-Directory-Domain-Services/blob/master/Instructions/Labs/LAB_03_exercise_configure_user_management_operations.md)

You build a small OU (organizational unit) structure for three cities, create contractor accounts, a universal admin group, use Protected Users, delegate password resets, search by attribute and handle the account lifecycle.

- [ ] Create the OUs `Sydney`, `Melbourne` and `Brisbane`.
- [ ] Create `SydneyContractor` with an account expiry date, then copy it to create `MelbourneContractor` and `BrisbaneContractor`, and move each to its city OU.
- [ ] Create the universal security group `Sydney Administrators` in the Sydney OU and add `SydneyContractor` to it.
- [ ] Add `SydneyContractor` to the `Protected Users` group.
- [ ] Delegate "reset user passwords and force password change at next logon" on the Sydney OU to `Sydney Administrators`.
- [ ] Set the City attribute of `SydneyContractor` to Sydney and find the user with an advanced search on that attribute.
- [ ] Disable `MelbourneContractor`.
- [ ] Reset the password of `BrisbaneContractor`.
- [ ] Verify: `Get-ADUser -Filter * -SearchBase "OU=Sydney,DC=tailwindtraders,DC=internal" -Properties City,AccountExpirationDate`, `Get-ADGroupMember "Protected Users"`.

**Azure adaptation**

- Nothing changes in Azure. Do everything on TAILWIND-DC1 signed in as `TAILWINDTRADERS\labadmin`.
- Do **not** add `labadmin` to Protected Users. Members of that group cannot use NTLM, and an RDP connection by IP address from a computer outside the domain relies on NTLM. You could lock yourself out.

---

## LAB_04 - Manage password policies

Official instructions: [LAB_04_exercise_manage_password_policies.md](https://github.com/MicrosoftLearning/AZ-1008-Administer-Active-Directory-Domain-Services/blob/master/Instructions/Labs/LAB_04_exercise_manage_password_policies.md)

You tighten the domain password policy, add a stricter fine-grained password policy for domain admins, and turn on the AD Recycle Bin.

- [ ] Set the minimum password length in the Default Domain Policy to 14 characters.
- [ ] Create a fine-grained password policy (Password Settings Object) with precedence 1 and a minimum length of 16, applied to `Domain Admins`.
- [ ] Enable the Active Directory Recycle Bin.
- [ ] Verify: `Get-ADDefaultDomainPasswordPolicy`, `Get-ADFineGrainedPasswordPolicy -Filter *`, `Get-ADUserResultantPasswordPolicy labadmin`, `Get-ADOptionalFeature -Filter 'Name -like "Recycle*"'`.

**Azure adaptation**

- `labadmin` is a member of Domain Admins, so the 16-character policy applies to it. Your current password keeps working, but the next one must have at least 16 characters.
- The Azure VM agent and auto-shutdown do not depend on these policies.

---

## LAB_05 - Configure security settings

Official instructions: [LAB_05_exercise_configure_security_settings.md](https://github.com/MicrosoftLearning/AZ-1008-Administer-Active-Directory-Domain-Services/blob/master/Instructions/Labs/LAB_05_exercise_configure_security_settings.md)

You restrict NTLM in the domain controller policy, audit user account management for the Sydney OU with a new GPO (Group Policy Object), and deny "log on as a service" to a group.

- [ ] Create the GPO `SydneyOUPolicy` linked to the Sydney OU, and enable Advanced Audit Policy "Audit User Account Management" for success and failure.
- [ ] In `SydneyOUPolicy`, add `Sydney Administrators` to the "Deny log on as a service" user right.
- [ ] **Do this one last.** In the Default Domain Controllers Policy, set "Network security: Restrict NTLM: NTLM authentication in this domain" to **Deny all**. Read the risk below first.
- [ ] Verify: `gpresult /h report.html` on DC1, `auditpol /get /subcategory:"User Account Management"`, and the NTLM operational log (Applications and Services Logs > Microsoft > Windows > NTLM).

**Azure adaptation: NTLM "Deny all" risk (to verify)**

- **Risk, not yet verified in this lab:** with "Deny all", both domain controllers refuse NTLM for domain accounts. Your workstation is not in the domain, connects by IP address and cannot reach Kerberos on DC1 (the NSG opens only TCP 3389), so Remote Desktop falls back to NTLM. RDP with `TAILWINDTRADERS\labadmin` may then fail on **both** VMs, because after LAB_02 both are domain controllers and there is no local account left on a DC.
- Do it **last**, after everything else is checked.
- Safer way to practise: first set "Network security: Restrict NTLM: Audit NTLM authentication in this domain", reconnect, and read the NTLM operational log to see what would be blocked. Microsoft recommends this order in [the policy reference](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/network-security-restrict-ntlm-ntlm-authentication-in-this-domain).
- Before applying "Deny all", check that Run Command works on DC1 (it runs through the Azure VM agent, not RDP):

  ```powershell
  az vm run-command invoke -g rg-apl1008-lab -n TAILWIND-DC1 --command-id RunPowerShellScript --scripts "hostname"
  ```

**Recovery path if RDP is blocked** (researched from Microsoft documentation, **not tested** in this lab)

The policy reference states that this setting does not affect interactive logon to the domain controller. With NLA (Network Level Authentication) enabled, RDP authenticates over the network before the logon screen; with NLA disabled, you type your credentials on the Windows logon screen instead.

1. Disable NLA on DC1 with the built-in Run Command, then restart DC1 (the command does not restart it):

   ```powershell
   az vm run-command invoke -g rg-apl1008-lab -n TAILWIND-DC1 --command-id DisableNLA
   az vm restart -g rg-apl1008-lab -n TAILWIND-DC1
   ```

2. Connect with RDP to DC1. Accept the warning, then sign in on the Windows logon screen as `TAILWINDTRADERS\labadmin`.
3. In Group Policy Management, edit the Default Domain Controllers Policy and set "Restrict NTLM: NTLM authentication in this domain" back to **not defined** (or "Disable"). Run `gpupdate /force` on DC1 and MBR1 (MBR1 receives the change by replication).
4. Turn NLA back on: System Properties > Remote > "Allow connections only from computers running Remote Desktop with Network Level Authentication".
5. If the logon screen is still refused, Run Command can run PowerShell as the local system on DC1 (`--command-id RunPowerShellScript`) to inspect the NTLM operational log and Group Policy results. If nothing works, delete the lab with `./scripts/cleanup-lab.ps1` and redeploy it: it is disposable.

References: [Run Command for Windows VMs](https://learn.microsoft.com/azure/virtual-machines/windows/run-command), [Status code 0x32 and you can't join a domain](https://learn.microsoft.com/troubleshoot/windows-server/active-directory/status-code-0x32-cannot-join-domain) (same setting, shows the "Allow all" fix).

Note: `SydneyOUPolicy` is linked to an OU that contains only user accounts. Its computer settings (audit, user rights) apply only to computer objects in that OU, so they have no effect until a computer is placed there. Worth understanding for the assessment.

---

## Extras (not in the official labs)

- [ ] **[Extra] Raise the functional levels** (only if you promoted DC1 at 2012 R2 in LAB_01): raise the **domain** level to Windows Server 2016 first, **then** the forest level. Verify with `(Get-ADDomain).DomainMode` and `(Get-ADForest).ForestMode`.
- [ ] **[Extra] DNS forwarder** on DC1 to `168.63.129.16` (see LAB_01), then on MBR1 `Resolve-DnsName learn.microsoft.com`.
- [ ] **[Extra] Restore a deleted object** from the Recycle Bin enabled in LAB_04 (for example delete and restore `BrisbaneContractor`), and check that its group memberships come back.
- [ ] **[Extra] Group Managed Service Account (gMSA)**: create the KDS root key, create a gMSA, allow a server to retrieve its password, install it, then verify with `Test-ADServiceAccount`.
- [ ] **[Extra] Move a domain controller to another site** (after LAB_02): move TAILWIND-MBR1 to the `Sydney` site in Active Directory Sites and Services (or `Move-ADDirectoryServer`), check it, then move it back to its original site.
  - Verify: `Get-ADDomainController -Filter * | Select-Object Name, Site`.
  - Azure: nothing to change. The VM keeps its IP `10.10.10.20` in `10.10.10.0/24`; the site exists only in Active Directory. Because that IP does not match the Sydney subnet, moving the DC back afterwards keeps the lab consistent.
- [ ] **[Extra] Bulk user management from a CSV file**, in a dedicated test OU (for example `OU=BulkTest`), never on existing accounts.
  - The CSV holds **no password**. Example `bulk-users.csv`:

    ```csv
    Name,SamAccountName,City
    Bulk User 01,bulkuser01,Perth
    Bulk User 02,bulkuser02,Perth
    Bulk User 03,bulkuser03,Adelaide
    ```

  - Create the accounts with one initial password typed at run time (at least 14 characters after LAB_04), and force a change at next logon:

    ```powershell
    $ou = "OU=BulkTest,DC=tailwindtraders,DC=internal"
    $initialPassword = Read-Host -Prompt "Initial password for the test users" -AsSecureString
    Import-Csv .\bulk-users.csv | ForEach-Object {
        New-ADUser -Name $_.Name -SamAccountName $_.SamAccountName -City $_.City -Path $ou `
            -AccountPassword $initialPassword -ChangePasswordAtLogon $true -Enabled $true
    }
    ```

  - Then practise a bulk change, for example: `Get-ADUser -Filter * -SearchBase $ou | Set-ADUser -Department "Contractors"`.
  - Verify: `Get-ADUser -Filter * -SearchBase $ou -Properties City, Department | Select-Object Name, City, Department`.
- [ ] **[Extra] Group Policy scope and processing order**, on a **dedicated test OU with test users only** (for example `OU=GPOTest` with a child OU `OU=GPOTest-Child`). Never use the Default Domain Policy, the Default Domain Controllers Policy, or the location of `labadmin` for this exercise.
  - Create two test GPOs with the same user setting but different values, link one to `GPOTest` and one to `GPOTest-Child`, and observe which one wins.
  - Then practise, one change at a time: link order (two GPOs on the same OU), **Block Inheritance** on the child OU, **Enforced** on the parent link, and **security filtering** to a test group.
  - Verify: `Get-GPInheritance -Target "OU=GPOTest-Child,OU=GPOTest,DC=tailwindtraders,DC=internal"` for the order, and the **Group Policy Modeling** wizard in Group Policy Management for the result for a test user (test users cannot sign in to a domain controller, and both VMs are DCs after LAB_02).
  - Clean up: unlink and delete the test GPOs when you are done.

---

## Before you stop for the day

- [ ] The VMs shut down automatically at the configured UTC time. If you stop earlier, deallocate them:

  ```powershell
  az vm deallocate -g rg-apl1008-lab -n TAILWIND-MBR1
  az vm deallocate -g rg-apl1008-lab -n TAILWIND-DC1
  ```

- [ ] When you no longer need the lab: `./scripts/cleanup-lab.ps1`.

## Microsoft Learn references

- [AD DS functional levels](https://learn.microsoft.com/windows-server/identity/ad-ds/active-directory-functional-levels)
- [Raise domain and forest functional levels](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/raise-domain-forest-functional-levels)
- [Protected Users security group](https://learn.microsoft.com/windows-server/security/credentials-protection-and-management/protected-users-security-group)
- [Fine-grained password policies](https://learn.microsoft.com/windows-server/identity/ad-ds/get-started/adac/fine-grained-password-policies)
- [Active Directory Recycle Bin](https://learn.microsoft.com/windows-server/identity/ad-ds/get-started/adac/active-directory-recycle-bin)
- [Advanced security audit policy settings](https://learn.microsoft.com/windows/security/threat-protection/auditing/advanced-security-audit-policy-settings)
- [Group Managed Service Accounts overview](https://learn.microsoft.com/windows-server/identity/ad-ds/manage/group-managed-service-accounts/group-managed-service-accounts/group-managed-service-accounts-overview)
