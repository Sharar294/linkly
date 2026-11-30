variable "proxmox_endpoint" {
  description = "Proxmox API URL, reached over Tailscale."
  type        = string
  default     = "https://pve:8006/"
}

variable "pool_id" {
  description = "Proxmox resource pool that the Terraform token is allowed to manage."
  type        = string
  default     = "linkly"
}

variable "gateway" {
  description = "LAN default gateway, also used as the DNS server."
  type        = string
  default     = "192.168.0.1"
}

variable "vm_user" {
  description = "Login user created on every VM by cloud-init."
  type        = string
  default     = "satad"
}

variable "ssh_public_key_path" {
  description = "Public key installed for vm_user."
  type        = string
  default     = "~/.ssh/id_ed25519_lab.pub"
}

variable "vms" {
  description = "VMs to create, keyed by name."
  type = map(object({
    node        = string # Proxmox host: pve or pve2
    template_id = number # 9000 on pve, 9001 on pve2
    datastore   = string # vm-storage on pve, local-zfs on pve2 (see lab-inventory.md)
    cores       = number
    memory_mb   = number
    disk_gb     = number
    ip          = string # static, inside 192.168.0.150-179
  }))

  validation {
    condition = alltrue([
      for vm in values(var.vms) :
      (vm.node == "pve" && vm.template_id == 9000 && vm.datastore == "vm-storage") ||
      (vm.node == "pve2" && vm.template_id == 9001 && vm.datastore == "local-zfs")
    ])
    error_message = "Use template 9000 with vm-storage on pve, or template 9001 with local-zfs on pve2. pve's local-lvm and pve2's vm-storage are too slow or unreliable for Linkly."
  }

  validation {
    condition = alltrue([
      for vm in values(var.vms) :
      tonumber(split(".", vm.ip)[3]) >= 150 && tonumber(split(".", vm.ip)[3]) <= 179
    ])
    error_message = "Linkly VM IPs must be in 192.168.0.150-179, outside the router's DHCP pool."
  }
}
