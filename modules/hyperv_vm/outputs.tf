output "vm_ids" {
  description = "IDs of the created Hyper-V VMs."
  value       = { for key, vm in hyperv_machine_instance.vm : key => vm.id }
}

output "vm_names" {
  description = "Names of the created Hyper-V VMs."
  value       = { for key, vm in hyperv_machine_instance.vm : key => vm.name }
}

output "boot_sources" {
  description = "Boot source (vhd or iso) used by each Hyper-V VM."
  value       = { for key, instance in local.instances : key => instance.boot_source }
}

output "ip_addresses" {
  description = "IP addresses reported by each VM's integration services (empty until the guest OS is up)."
  value       = { for key, vm in hyperv_machine_instance.vm : key => try(vm.network_adaptors[0].ip_addresses, []) }
}

output "os_disk_paths" {
  description = "Paths on the Hyper-V host of each VM's OS disk."
  value       = { for key, vhd in hyperv_vhd.os_disk : key => vhd.path }
}

output "unattend_iso_paths" {
  description = "Paths on the Hyper-V host of the generated unattend ISOs (vhd-booted VMs only)."
  value       = { for key, iso in hyperv_iso_image.unattend : key => iso.destination_iso_file_path }
}

output "switch_name" {
  description = "Name of the module-created virtual switch, or the global existing switch name."
  value       = local.switch_name
}
