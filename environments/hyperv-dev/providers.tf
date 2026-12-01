terraform {
  required_version = ">= 1.3.0"

  required_providers {
    hyperv = {
      source  = "taliesins/hyperv"
      version = "~> 1.2"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.4"
    }
  }
}

# Connects to the Hyper-V host over WinRM (HTTPS, port 5986, NTLM).
# Any argument left null falls back to the provider's HYPERV_* environment
# variable (e.g. HYPERV_PASSWORD), then to the provider default.
provider "hyperv" {
  host            = var.hyperv_host
  port            = var.hyperv_port
  https           = true
  insecure        = var.hyperv_insecure
  use_ntlm        = true
  user            = var.hyperv_user
  password        = var.hyperv_password
  cacert_path     = var.hyperv_cacert_path
  tls_server_name = var.hyperv_tls_server_name
  timeout         = var.hyperv_timeout
}
