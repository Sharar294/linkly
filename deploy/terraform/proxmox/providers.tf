# Credentials come from the PROXMOX_VE_API_TOKEN environment variable
# (format: terraform@pve!linkly=<secret>). Never put the token in a file.
provider "proxmox" {
  endpoint = var.proxmox_endpoint

  # Proxmox uses a self-signed certificate. Acceptable on the tailnet for now;
  # replace with a trusted certificate as a G9 hardening task.
  insecure = true
}
