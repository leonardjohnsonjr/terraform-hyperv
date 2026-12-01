module "vm" {
  source = "../../modules/hyperv_vm"

  site_name    = var.site_name
  environment  = var.environment
  vendor       = var.vendor
  product_type = var.product_type

  vm_root_path  = var.vm_root_path
  vhd_root_path = var.vhd_root_path

  create_switch              = var.create_switch
  switch_name                = var.switch_name
  switch_type                = var.switch_type
  switch_net_adapter_names   = var.switch_net_adapter_names
  switch_allow_management_os = var.switch_allow_management_os

  base_vhd_path   = var.base_vhd_path
  iso_path        = var.iso_path
  inject_unattend = var.inject_unattend
  time_zone       = var.time_zone
  admin_username  = var.admin_username
  admin_password  = var.admin_password
  tags            = var.tags
  hyperv_vm_roles = var.hyperv_vm_roles
}
