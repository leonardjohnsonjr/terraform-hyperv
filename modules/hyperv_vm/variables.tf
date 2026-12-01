# Hostname standard: <Site><Environment><Type><Vendor><ProductType><Instance>
# e.g. "dcprdconomhzn01" = dc (Datacenter) + prd (Production) +
# con (Connection Server) + om (Omnissa) + hzn (Horizon) + 01.
# <Type> comes from each hyperv_vm_roles entry (its key, or its "type").

variable "site_name" {
  description = "<Site> code in the hostname standard (e.g. \"dc\" = Datacenter)."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]+$", var.site_name))
    error_message = "site_name must be lowercase letters and digits only (no separators)."
  }
}

variable "environment" {
  description = "<Environment> code in the hostname standard (e.g. \"prd\" = Production)."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]+$", var.environment))
    error_message = "environment must be lowercase letters and digits only (no separators)."
  }
}

variable "vendor" {
  description = "Default <Vendor> code in the hostname standard (e.g. \"om\" = Omnissa). Roles can override it."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]+$", var.vendor))
    error_message = "vendor must be lowercase letters and digits only (no separators)."
  }
}

variable "product_type" {
  description = "Default <ProductType> code in the hostname standard (e.g. \"hzn\" = Horizon). Roles can override it."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]+$", var.product_type))
    error_message = "product_type must be lowercase letters and digits only (no separators)."
  }
}

variable "vm_root_path" {
  description = "Folder on the Hyper-V host where VM configuration folders are stored. Must already exist on the host."
  type        = string
  default     = "C:\\HyperV\\Virtual Machines"
}

variable "vhd_root_path" {
  description = "Folder on the Hyper-V host where VM OS disks (and generated unattend ISOs) are stored. Must already exist on the host."
  type        = string
  default     = "C:\\HyperV\\Virtual Hard Disks"
}

variable "create_switch" {
  description = "Whether to create a Hyper-V virtual switch. When false, switch_name must name an existing switch."
  type        = bool
  default     = false
}

variable "switch_name" {
  description = "Name of the virtual switch to create (create_switch = true) or use (create_switch = false). Defaults to <site>-<env>-<app>-vswitch when creating."
  type        = string
  default     = null
}

variable "switch_type" {
  description = "Type of the module-created switch: External, Internal, or Private."
  type        = string
  default     = "Internal"

  validation {
    condition     = contains(["External", "Internal", "Private"], var.switch_type)
    error_message = "switch_type must be one of External, Internal, Private."
  }
}

variable "switch_net_adapter_names" {
  description = "Physical host network adapter(s) bound to the module-created switch. Required when switch_type is External."
  type        = list(string)
  default     = []
}

variable "switch_allow_management_os" {
  description = "Whether the Hyper-V host shares the module-created External switch's adapter."
  type        = bool
  default     = true
}

variable "base_vhd_path" {
  description = "Default path on the Hyper-V host to a sysprepped base VHDX, used by roles with boot_source = \"vhd\" that do not override it."
  type        = string
  default     = null
}

variable "iso_path" {
  description = "Default path on the Hyper-V host to an OS install ISO, used by roles with boot_source = \"iso\" that do not override it."
  type        = string
  default     = null
}

variable "inject_unattend" {
  description = "For boot_source = \"vhd\" roles, build and attach an unattend ISO that sets the computer name and local admin account during OOBE. Requires admin_password."
  type        = bool
  default     = true
}

variable "time_zone" {
  description = "Windows time zone ID written to the unattend file (e.g. \"UTC\", \"Eastern Standard Time\")."
  type        = string
  default     = "UTC"
}

variable "admin_username" {
  description = "Local administrator username created by the unattend file. Use \"Administrator\" to only set the built-in account's password."
  type        = string
  default     = "localadmin"
}

variable "admin_password" {
  description = "Local administrator password written to the unattend file. Required when inject_unattend is true and any role uses boot_source = \"vhd\"."
  type        = string
  sensitive   = true
  default     = null

  validation {
    condition     = var.admin_password == null || length(coalesce(var.admin_password, "x")) >= 12
    error_message = "admin_password must be at least 12 characters."
  }
}

variable "tags" {
  description = "Key/value pairs written into the Notes field of every VM (Hyper-V has no native tags)."
  type        = map(string)
  default     = {}
}

variable "hyperv_vm_roles" {
  description = "Map of Hyper-V VM roles to VM settings."
  type = map(object({
    instance_count       = number
    type                 = optional(string) # <Type> code; defaults to the role key (e.g. "con" = Connection Server)
    vendor               = optional(string) # overrides var.vendor
    product_type         = optional(string) # overrides var.product_type
    boot_source          = optional(string, "vhd")
    base_vhd_path        = optional(string)
    vhd_clone_type       = optional(string, "copy")
    iso_path             = optional(string)
    generation           = optional(number, 2)
    processor_count      = optional(number, 2)
    memory_startup_mb    = optional(number, 4096)
    dynamic_memory       = optional(bool, false)
    memory_minimum_mb    = optional(number, 1024)
    memory_maximum_mb    = optional(number, 8192)
    os_disk_size_gb      = optional(number, 64)
    switch_name          = optional(string)
    vlan_id              = optional(number)
    secure_boot          = optional(bool, true)
    secure_boot_template = optional(string, "MicrosoftWindows")
    state                = optional(string, "Running")
    wait_for_ips         = optional(bool)
    tags                 = optional(map(string), {})
  }))
  default = {}

  validation {
    condition     = alltrue([for role in var.hyperv_vm_roles : role.instance_count >= 1])
    error_message = "Each Hyper-V VM role instance_count must be at least 1."
  }

  validation {
    condition     = alltrue([for role in var.hyperv_vm_roles : role.instance_count <= 99])
    error_message = "Each Hyper-V VM role instance_count must be at most 99 (two-digit <Instance> number)."
  }

  validation {
    condition = alltrue([
      for role_name, role in var.hyperv_vm_roles : alltrue([
        for code in [coalesce(role.type, role_name), coalesce(role.vendor, "x"), coalesce(role.product_type, "x")] :
        can(regex("^[a-z0-9]+$", code))
      ])
    ])
    error_message = "Each Hyper-V VM role's type (or role key when type is unset), vendor and product_type must be lowercase letters and digits only."
  }

  validation {
    condition     = alltrue([for role in var.hyperv_vm_roles : contains(["vhd", "iso"], role.boot_source)])
    error_message = "Each Hyper-V VM role boot_source must be \"vhd\" or \"iso\"."
  }

  validation {
    condition     = alltrue([for role in var.hyperv_vm_roles : contains(["copy", "differencing"], role.vhd_clone_type)])
    error_message = "Each Hyper-V VM role vhd_clone_type must be \"copy\" or \"differencing\"."
  }

  validation {
    condition     = alltrue([for role in var.hyperv_vm_roles : contains([1, 2], role.generation)])
    error_message = "Each Hyper-V VM role generation must be 1 or 2."
  }

  validation {
    condition     = alltrue([for role in var.hyperv_vm_roles : contains(["Running", "Off"], role.state)])
    error_message = "Each Hyper-V VM role state must be \"Running\" or \"Off\"."
  }

  validation {
    condition     = alltrue([for role in var.hyperv_vm_roles : role.os_disk_size_gb >= 30])
    error_message = "Each Hyper-V VM role os_disk_size_gb must be at least 30."
  }

  validation {
    condition     = alltrue([for role in var.hyperv_vm_roles : role.memory_startup_mb >= 512 && role.memory_startup_mb % 2 == 0])
    error_message = "Each Hyper-V VM role memory_startup_mb must be an even number of at least 512."
  }

  validation {
    condition = alltrue([
      for role in var.hyperv_vm_roles :
      !role.dynamic_memory || (role.memory_minimum_mb <= role.memory_startup_mb && role.memory_startup_mb <= role.memory_maximum_mb)
    ])
    error_message = "When dynamic_memory is true, memory_minimum_mb <= memory_startup_mb <= memory_maximum_mb must hold."
  }
}
