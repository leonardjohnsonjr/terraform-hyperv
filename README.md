# terraform-hyperv

Terraform configuration for provisioning Windows Server VMs (and, optionally,
a virtual switch) on an on-premises Hyper-V host. It is built as a reusable
module plus environment-specific configurations, mirroring the layout of
[terraform-azure](../terraform-azure).

It uses the community [`taliesins/hyperv`](https://registry.terraform.io/providers/taliesins/hyperv/latest)
provider, which drives the Hyper-V host remotely over **WinRM (HTTPS, port
5986)**, so Terraform runs on your workstation (Linux, macOS or Windows), not
on the host itself.

## Repository layout

```
.
├── modules/
│   └── hyperv_vm/            # Reusable module: optional vSwitch, OS disks,
│       │                     # unattend ISOs, and Hyper-V VMs
│       └── templates/
│           └── unattend.xml.tftpl
└── environments/
    └── hyperv-dev/           # Dev environment: provider/WinRM connection,
                              # concrete variable values, local state backend
```

### `modules/hyperv_vm`

Provisions, per role (e.g. `web`, `app`):

- Optionally, a virtual switch (`create_switch`): `External`, `Internal` or
  `Private`. Otherwise VMs attach to an existing switch (`switch_name`,
  globally or per role)
- An OS disk per instance, depending on the role's **`boot_source`**:
  - **`vhd`**: cloned from a sysprepped base VHDX (`base_vhd_path`), as a full
    `copy` (default) or a `differencing` child disk (`vhd_clone_type`)
  - **`iso`**: a blank, dynamically expanding VHDX of `os_disk_size_gb`, with
    the install ISO (`iso_path`) attached and set first in the boot order
- For `vhd` roles (when `inject_unattend = true`), a small **unattend ISO**
  built on the host and attached as a second DVD drive. During OOBE it sets
  the computer name to the VM name, the time zone, the built-in Administrator
  password, and creates `admin_username` as a local administrator (both with
  `admin_password`)
- A `hyperv_machine_instance` per instance, named by the hostname standard
  (below), with generation 1 or 2, CPU, static or dynamic memory, optional
  VLAN, and secure boot for generation 2

Hyper-V has no native tags, so `tags` (plus `Name`, `Role`, `Type`, `Vendor`
and `ProductType`) are written to each VM's **Notes** field as `key=value`
lines.

### Hostname standard

VM names follow `<Site><Environment><Type><Vendor><ProductType><Instance>`,
lowercase with no separators:

| Part            | Example | Meaning           | Set by                                         |
|-----------------|---------|-------------------|------------------------------------------------|
| `<Site>`        | `dc`    | Datacenter        | `site_name`                                    |
| `<Environment>` | `prd`   | Production        | `environment`                                  |
| `<Type>`        | `con`   | Connection Server | the role's key in `hyperv_vm_roles`, or its `type` |
| `<Vendor>`      | `om`    | Omnissa           | `vendor`, or the role's `vendor`               |
| `<ProductType>` | `hzn`   | Horizon           | `product_type`, or the role's `product_type`   |
| `<Instance>`    | `01`    | Instance number   | `01`–`99`, from the role's `instance_count`    |

Example: `dcprdconomhzn01`. The plan fails if a code contains anything other
than lowercase letters and digits, if two roles resolve to the same hostname,
or (when `inject_unattend = true`) if a name exceeds 15 characters.

See [modules/hyperv_vm/variables.tf](modules/hyperv_vm/variables.tf) and
[modules/hyperv_vm/outputs.tf](modules/hyperv_vm/outputs.tf) for the full
input/output contract.

### `environments/hyperv-dev`

A single environment that configures the provider's WinRM connection and calls
`modules/hyperv_vm` with the values in
[environments/hyperv-dev/terraform.tfvars](environments/hyperv-dev/terraform.tfvars).
State is stored locally (`backend.tf`) as `terraform.tfstate`.

The sample tfvars defines one role of each kind: `web` (cloned from a base
VHDX) and `app` (installed from ISO).

## Prerequisites

### Workstation

- [Terraform](https://developer.hashicorp.com/terraform/downloads) `>= 1.3.0`
- Network access to the Hyper-V host on TCP 5986

### Hyper-V host (one-time setup)

Run in an elevated PowerShell on the host. These steps assume a workgroup or
domain host with a self-signed WinRM certificate. If you already have a
certificate from your own CA, use its thumbprint instead.

1. **Enable PowerShell remoting with a WinRM HTTPS listener and open the firewall:**

   ```powershell
   Enable-PSRemoting -Force

   $cert = New-SelfSignedCertificate -DnsName "hyperv01.lab.local" `
     -CertStoreLocation Cert:\LocalMachine\My
   New-Item -Path WSMan:\localhost\Listener -Transport HTTPS -Address * `
     -CertificateThumbPrint $cert.Thumbprint -Force
   New-NetFirewallRule -DisplayName "WinRM HTTPS" -Direction Inbound `
     -Protocol TCP -LocalPort 5986 -Action Allow

   # Export the certificate so Terraform can verify it
   Export-Certificate -Cert $cert -FilePath C:\hyperv-winrm.cer
   ```

   The `-DnsName` must match the name you put in `hyperv_host` (or set
   `hyperv_tls_server_name` if you connect by IP).

2. **Create the folders Terraform uses** (the provider copies its remote
   scripts to `C:\Temp` by default):

   ```powershell
   New-Item -ItemType Directory -Force -Path `
     C:\Temp, "C:\HyperV\Virtual Machines", "C:\HyperV\Virtual Hard Disks", `
     C:\HyperV\Images, C:\HyperV\ISO
   ```

3. **If `hyperv_user` is a local account other than the built-in
   `Administrator`**, allow it to get an elevated token over remote NTLM:

   ```powershell
   New-ItemProperty -Path HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System `
     -Name LocalAccountTokenFilterPolicy -Value 1 -PropertyType DWord -Force
   ```

4. **Place your boot media on the host:**
   - For `vhd` roles: a **sysprepped** Windows Server VHDX at `base_vhd_path`.
     Build a VM, install updates and tools, run
     `C:\Windows\System32\Sysprep\sysprep.exe /generalize /oobe /shutdown`,
     then copy its VHDX (generation 2 → GPT/UEFI, generation 1 → MBR/BIOS;
     match the role's `generation`).
   - For `iso` roles: a Windows Server install ISO at `iso_path`.

Back on your workstation, convert the exported certificate to PEM and point
`hyperv_cacert_path` at it:

```bash
openssl x509 -inform der -in hyperv-winrm.cer -out hyperv-winrm.pem
```

`hyperv_insecure = true` skips certificate verification entirely. It works,
but use it only as a last resort.

## Secrets

Two secrets are needed, and neither is stored in `terraform.tfvars` or
committed anywhere in this repo:

| Variable          | Purpose                                                       | Env var alternative                           |
|-------------------|---------------------------------------------------------------|-----------------------------------------------|
| `hyperv_password` | Password for `hyperv_user` (WinRM to the host)                | `HYPERV_PASSWORD` or `TF_VAR_hyperv_password` |
| `admin_password`  | Local admin password for `vhd`-booted VMs (unattend file)     | `TF_VAR_admin_password`                       |

Set them locally, before running `plan`/`apply`, using one of:

- A gitignored `secrets.auto.tfvars` file in `environments/hyperv-dev/`,
  copied from the committed sample:

  ```bash
  cd environments/hyperv-dev
  cp secrets.auto.tfvars.sample secrets.auto.tfvars
  chmod 600 secrets.auto.tfvars
  # edit secrets.auto.tfvars and replace the placeholders
  ```

- Or environment variables, which avoid writing the passwords to disk:

  ```bash
  export HYPERV_PASSWORD='<hyper-v host admin password>'
  export TF_VAR_admin_password='<your strong password>'
  ```

`admin_password` must be at least 12 characters and should meet Windows
complexity rules. It is only required when `inject_unattend = true` and at
least one role uses `boot_source = "vhd"`.

**Where the admin password ends up in plaintext.** These are normal for this
approach, not bugs:

- Terraform state (`environments/*/terraform.tfstate*`): gitignored, treat as
  sensitive
- The generated unattend archive at `environments/hyperv-dev/.generated/*.zip`:
  gitignored
- The unattend ISO on the Hyper-V host (see `unattend_iso_paths` output) and,
  after first boot, Windows' own copy under `C:\Windows\Panther` inside the guest

Change the admin password after first boot if those locations are a concern.

## Usage

```bash
cd environments/hyperv-dev

# One-time: create your local secrets file (or export the env vars above)
cp secrets.auto.tfvars.sample secrets.auto.tfvars
chmod 600 secrets.auto.tfvars

# One-time: provider plugins and backend
terraform init

# Review the plan
terraform plan

# Apply
terraform apply
```

Adjust `terraform.tfvars` for non-secret settings: the host connection, host
folder paths, switch, boot media paths, and VM roles (boot source, generation,
CPU, memory, disk, VLAN, tags). The values committed there (`hyperv01.lab.local`,
the `External` switch name, and the image/ISO paths) are placeholders. Replace
them with your own. `Get-VMSwitch` and `Get-NetAdapter` on the host list the
switch and adapter names.

### What to expect per boot source

- **`vhd`**: the VM boots the cloned image, runs OOBE unattended with the
  generated answer file, and comes up named after the VM. Terraform waits for
  an IP (via integration services) and reports it in the `ip_addresses`
  output.
- **`iso`**: the VM boots Windows Setup from the ISO. Open it in Hyper-V
  Manager / `vmconnect` and **press a key** at "Press any key to boot from CD
  or DVD" (generation 2 VMs skip to the empty disk if you miss it, so just
  restart the VM), then complete Setup. Terraform does not wait for an IP for
  these VMs, because there is no OS yet. Run `terraform refresh` after the
  install to pick up the IP.

### Notes and limitations

- `os_disk_size_gb` applies to `iso` roles (blank disk). `vhd` roles inherit
  the base image's disk size. Expand it afterwards with `Resize-VHD` and
  extend the partition in the guest.
- `differencing` disks are fast and small, but the base VHDX must never be
  modified, moved or deleted while child VMs exist. Use `copy` if in doubt.
- With `inject_unattend = true`, VM names must be 15 characters or fewer
  (the Windows computer-name limit). The plan fails with a clear message if
  they are not.
- Changing `admin_password` rebuilds the unattend ISO, but it has no effect on
  VMs that have already finished OOBE.

To tear everything down:

```bash
terraform destroy
```

This removes the VMs, their OS disks, the unattend ISOs and (if created) the
switch. It never touches the base VHDX or the install ISO.

## Adding a new environment

Copy `environments/hyperv-dev` to a new directory (e.g. `environments/hyperv-prod`),
then:

- Update `terraform.tfvars`: the host, `environment`, and paths
- Update `backend.tf`: point `path` at a different state file, or move to a
  remote backend
- Supply that environment's secrets via its own `secrets.auto.tfvars` (copied
  from `secrets.auto.tfvars.sample`) or the environment variables above
