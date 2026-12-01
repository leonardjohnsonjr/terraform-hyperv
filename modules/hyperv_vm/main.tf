terraform {
  required_providers {
    hyperv = {
      source = "taliesins/hyperv"
    }
    archive = {
      source = "hashicorp/archive"
    }
  }
}

locals {
  switch_name = var.create_switch ? hyperv_network_switch.switch[0].name : var.switch_name

  # Hostname standard: <Site><Environment><Type><Vendor><ProductType><Instance>
  #   e.g. dc + prd + con + om + hzn + 01 = "dcprdconomhzn01"
  # Type defaults to the role key; Vendor/ProductType default to the module-wide
  # values. All codes are lowercase alphanumeric with no separators.
  role_codes = {
    for role_name, role in var.hyperv_vm_roles : role_name => {
      type         = coalesce(role.type, role_name)
      vendor       = coalesce(role.vendor, var.vendor)
      product_type = coalesce(role.product_type, var.product_type)
    }
  }

  role_instances = flatten([
    for role_name, role in var.hyperv_vm_roles : [
      for index in range(role.instance_count) : {
        key = "${role_name}-${index + 1}"
        name = format("%s%s%s%s%s%02d",
          var.site_name,
          var.environment,
          local.role_codes[role_name].type,
          local.role_codes[role_name].vendor,
          local.role_codes[role_name].product_type,
          index + 1,
        )
        role_name            = role_name
        boot_source          = role.boot_source
        base_vhd_path        = role.base_vhd_path != null ? role.base_vhd_path : var.base_vhd_path
        vhd_clone_type       = role.vhd_clone_type
        iso_path             = role.iso_path != null ? role.iso_path : var.iso_path
        generation           = role.generation
        processor_count      = role.processor_count
        memory_startup_mb    = role.memory_startup_mb
        dynamic_memory       = role.dynamic_memory
        memory_minimum_mb    = role.memory_minimum_mb
        memory_maximum_mb    = role.memory_maximum_mb
        os_disk_size_gb      = role.os_disk_size_gb
        switch_name          = role.switch_name
        vlan_id              = role.vlan_id
        secure_boot          = role.secure_boot
        secure_boot_template = role.secure_boot_template
        state                = role.state
        # An ISO-booted VM has no OS (and no integration services) until it is
        # installed, so waiting for an IP would only time out.
        wait_for_ips = role.wait_for_ips != null ? role.wait_for_ips : role.boot_source == "vhd" && role.state == "Running"
        tags = merge(var.tags, role.tags, {
          Role        = role_name
          Type        = local.role_codes[role_name].type
          Vendor      = local.role_codes[role_name].vendor
          ProductType = local.role_codes[role_name].product_type
        })
      }
    ]
  ])

  instances = {
    for instance in local.role_instances : instance.key => merge(instance, {
      tags = merge(instance.tags, { Name = instance.name })
    })
  }

  unattend_instances = {
    for key, instance in local.instances : key => instance
    if var.inject_unattend && instance.boot_source == "vhd"
  }

  # Generation 2 VMs only have SCSI controllers; generation 1 VMs boot from IDE.
  # Layout per generation:
  #   gen 2: SCSI 0:0 OS disk, SCSI 0:1 install ISO, SCSI 0:2 unattend ISO
  #   gen 1: IDE  0:0 OS disk, IDE  1:0 install ISO, IDE  1:1 unattend ISO
  disk_layout = {
    1 = { controller_type = "Ide", os = [0, 0], install_dvd = [1, 0], unattend_dvd = [1, 1] }
    2 = { controller_type = "Scsi", os = [0, 0], install_dvd = [0, 1], unattend_dvd = [0, 2] }
  }

  # XML-escaped for the unattend template. A null password renders as "" so
  # the hyperv_iso_image precondition (not templatefile) reports the problem.
  admin_password_xml = var.admin_password == null ? "" : replace(replace(replace(replace(replace(
  var.admin_password, "&", "&amp;"), "<", "&lt;"), ">", "&gt;"), "\"", "&quot;"), "'", "&apos;")
}

resource "hyperv_network_switch" "switch" {
  count = var.create_switch ? 1 : 0

  name                = coalesce(var.switch_name, "${var.site_name}${var.environment}${var.vendor}${var.product_type}-vswitch")
  notes               = "Managed by Terraform"
  switch_type         = var.switch_type
  net_adapter_names   = var.switch_type == "External" ? var.switch_net_adapter_names : []
  allow_management_os = var.switch_type == "External" ? var.switch_allow_management_os : true

  lifecycle {
    precondition {
      condition     = var.switch_type != "External" || length(var.switch_net_adapter_names) > 0
      error_message = "switch_net_adapter_names must list at least one host adapter when switch_type is External."
    }
  }
}

resource "hyperv_vhd" "os_disk" {
  for_each = local.instances

  path = "${var.vhd_root_path}\\${each.value.name}-os.vhdx"

  # boot_source = "vhd": copy the base image, or create a differencing child of it.
  source      = each.value.boot_source == "vhd" && each.value.vhd_clone_type == "copy" ? each.value.base_vhd_path : null
  parent_path = each.value.boot_source == "vhd" && each.value.vhd_clone_type == "differencing" ? each.value.base_vhd_path : null

  # boot_source = "iso": blank dynamically expanding disk for the installer.
  vhd_type = each.value.boot_source == "iso" ? "Dynamic" : null
  size     = each.value.boot_source == "iso" ? each.value.os_disk_size_gb * 1024 * 1024 * 1024 : null

  lifecycle {
    precondition {
      condition     = each.value.boot_source != "vhd" || each.value.base_vhd_path != null
      error_message = "A base_vhd_path must be provided, either globally or per Hyper-V VM role, for roles with boot_source = \"vhd\"."
    }

    precondition {
      condition     = each.value.boot_source != "iso" || each.value.iso_path != null
      error_message = "An iso_path must be provided, either globally or per Hyper-V VM role, for roles with boot_source = \"iso\"."
    }
  }
}

data "archive_file" "unattend" {
  for_each = local.unattend_instances

  type        = "zip"
  output_path = "${path.root}/.generated/${each.value.name}-unattend.zip"

  # Both names: Windows looks for Autounattend.xml / Unattend.xml at the root
  # of removable media during the implicit answer-file search.
  dynamic "source" {
    for_each = toset(["Autounattend.xml", "Unattend.xml"])
    content {
      filename = source.value
      content = templatefile("${path.module}/templates/unattend.xml.tftpl", {
        computer_name        = each.value.name
        time_zone            = var.time_zone
        admin_username       = var.admin_username
        admin_password       = local.admin_password_xml
        create_local_account = lower(var.admin_username) != "administrator"
      })
    }
  }
}

resource "hyperv_iso_image" "unattend" {
  for_each = local.unattend_instances

  source_zip_file_path      = data.archive_file.unattend[each.key].output_path
  destination_iso_file_path = "${var.vhd_root_path}\\${each.value.name}-unattend.iso"
  volume_name               = "UNATTEND"
  iso_file_system_type      = "iso9660|joliet"

  lifecycle {
    precondition {
      condition     = var.admin_password != null
      error_message = "admin_password must be set when inject_unattend is true and a role uses boot_source = \"vhd\" (or set inject_unattend = false)."
    }

    precondition {
      condition     = length(each.value.name) <= 15
      error_message = "Windows computer names are limited to 15 characters; shorten the site/environment/type/vendor/product_type codes, or set inject_unattend = false."
    }
  }
}

resource "hyperv_machine_instance" "vm" {
  for_each = local.instances

  name                 = each.value.name
  path                 = var.vm_root_path
  generation           = each.value.generation
  processor_count      = each.value.processor_count
  memory_startup_bytes = each.value.memory_startup_mb * 1024 * 1024
  # The provider accepts only one of dynamic_memory / static_memory.
  dynamic_memory       = each.value.dynamic_memory ? true : null
  static_memory        = each.value.dynamic_memory ? null : true
  memory_minimum_bytes = each.value.dynamic_memory ? each.value.memory_minimum_mb * 1024 * 1024 : null
  memory_maximum_bytes = each.value.dynamic_memory ? each.value.memory_maximum_mb * 1024 * 1024 : null
  checkpoint_type      = "Production"
  state                = each.value.state
  notes                = join("\n", [for k, v in each.value.tags : "${k}=${v}"])

  automatic_start_action = "StartIfRunning"
  automatic_stop_action  = "ShutDown"

  network_adaptors {
    name         = "${each.value.name}-nic"
    switch_name  = coalesce(each.value.switch_name, local.switch_name)
    vlan_access  = each.value.vlan_id != null
    vlan_id      = each.value.vlan_id
    wait_for_ips = each.value.wait_for_ips
  }

  hard_disk_drives {
    controller_type     = local.disk_layout[each.value.generation].controller_type
    controller_number   = local.disk_layout[each.value.generation].os[0]
    controller_location = local.disk_layout[each.value.generation].os[1]
    path                = hyperv_vhd.os_disk[each.key].path
  }

  dynamic "dvd_drives" {
    for_each = each.value.boot_source == "iso" ? [each.value.iso_path] : []
    content {
      controller_number   = local.disk_layout[each.value.generation].install_dvd[0]
      controller_location = local.disk_layout[each.value.generation].install_dvd[1]
      path                = dvd_drives.value
    }
  }

  dynamic "dvd_drives" {
    for_each = contains(keys(local.unattend_instances), each.key) ? [hyperv_iso_image.unattend[each.key].destination_iso_file_path] : []
    content {
      controller_number   = local.disk_layout[each.value.generation].unattend_dvd[0]
      controller_location = local.disk_layout[each.value.generation].unattend_dvd[1]
      path                = dvd_drives.value
    }
  }

  # Firmware settings (secure boot, boot order) only exist on generation 2 VMs.
  dynamic "vm_firmware" {
    for_each = each.value.generation == 2 ? [1] : []
    content {
      enable_secure_boot   = each.value.secure_boot ? "On" : "Off"
      secure_boot_template = each.value.secure_boot ? each.value.secure_boot_template : null

      dynamic "boot_order" {
        for_each = each.value.boot_source == "iso" ? [1] : []
        content {
          boot_type           = "DvdDrive"
          controller_number   = local.disk_layout[2].install_dvd[0]
          controller_location = local.disk_layout[2].install_dvd[1]
        }
      }

      boot_order {
        boot_type           = "HardDiskDrive"
        controller_number   = local.disk_layout[2].os[0]
        controller_location = local.disk_layout[2].os[1]
      }
    }
  }

  lifecycle {
    precondition {
      condition     = coalesce(each.value.switch_name, local.switch_name, "__none__") != "__none__"
      error_message = "A switch_name must be provided when create_switch is false, either globally or per Hyper-V VM role."
    }
  }
}
