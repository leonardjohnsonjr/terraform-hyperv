output "vm_ids" {
  description = "IDs of the Hyper-V VMs."
  value       = module.vm.vm_ids
}

output "vm_names" {
  description = "Names of the Hyper-V VMs."
  value       = module.vm.vm_names
}

output "boot_sources" {
  description = "Boot source (vhd or iso) used by each Hyper-V VM."
  value       = module.vm.boot_sources
}

output "ip_addresses" {
  description = "IP addresses reported by each VM's integration services (empty until the guest OS is up)."
  value       = module.vm.ip_addresses
}

output "os_disk_paths" {
  description = "Paths on the Hyper-V host of each VM's OS disk."
  value       = module.vm.os_disk_paths
}

output "unattend_iso_paths" {
  description = "Paths on the Hyper-V host of the generated unattend ISOs (vhd-booted VMs only)."
  value       = module.vm.unattend_iso_paths
}

output "switch_name" {
  description = "Name of the virtual switch the VMs are connected to."
  value       = module.vm.switch_name
}
