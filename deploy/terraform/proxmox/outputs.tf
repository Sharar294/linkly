output "vm_ips" {
  description = "Static IP of each VM."
  value       = { for name, vm in var.vms : name => vm.ip }
}

output "ssh_commands" {
  description = "How to reach each VM from your Mac (jumping through its Proxmox host)."
  value = {
    for name, vm in var.vms :
    name => "ssh -J root@${vm.node} ${var.vm_user}@${vm.ip}"
  }
}
