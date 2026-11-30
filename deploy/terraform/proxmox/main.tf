resource "proxmox_virtual_environment_vm" "vm" {
  for_each = var.vms

  name      = each.key
  node_name = each.value.node
  pool_id   = var.pool_id
  tags      = ["linkly", "terraform"]

  on_boot       = true
  started       = true
  scsi_hardware = "virtio-scsi-single"

  # Full clone: the VM gets its own disk and doesn't depend on the template.
  clone {
    vm_id        = each.value.template_id
    node_name    = each.value.node
    datastore_id = each.value.datastore
    full         = true
  }

  # The guest agent is baked into the templates; Terraform uses it to read the VM's IP.
  agent {
    enabled = true
  }

  operating_system {
    type = "l26"
  }

  # "host" passes the real CPU through. Required on pve2, whose Opteron 6174
  # doesn't support the Proxmox default (x86-64-v2-AES).
  cpu {
    cores = each.value.cores
    type  = "host"
  }

  memory {
    dedicated = each.value.memory_mb
  }

  disk {
    datastore_id = each.value.datastore
    interface    = "scsi0"
    size         = each.value.disk_gb
    iothread     = true
    discard      = "on"
    ssd          = true
  }

  network_device {
    bridge = "vmbr0"
  }

  # Match the template's serial console so `qm terminal` works.
  serial_device {}

  vga {
    type = "serial0"
  }

  initialization {
    datastore_id = each.value.datastore

    ip_config {
      ipv4 {
        address = "${each.value.ip}/24"
        gateway = var.gateway
      }
    }

    dns {
      servers = [var.gateway]
    }

    user_account {
      username = var.vm_user
      keys     = [trimspace(file(pathexpand(var.ssh_public_key_path)))]
    }
  }
}
