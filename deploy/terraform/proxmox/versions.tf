terraform {
  required_version = ">= 1.9"

  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "~> 0.78"
    }
  }

  # State is local for now. Move it to the S3 backend once the
  # AWS foundation tasks in G0 are done.
}
