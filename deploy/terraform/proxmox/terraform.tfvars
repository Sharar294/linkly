# No secrets in this file. It is committed to the repo.
vms = {
  jenkins-controller = {
    node        = "pve"
    template_id = 9000
    datastore   = "vm-storage"
    cores       = 2
    memory_mb   = 4096
    disk_gb     = 40
    ip          = "192.168.0.150"
  }

  jenkins-agent = {
    node        = "pve2"
    template_id = 9001
    datastore   = "local-zfs"
    cores       = 6
    memory_mb   = 12288
    disk_gb     = 100
    ip          = "192.168.0.151"
  }
}
