# Lab inventory
 
Last updated: 2026-11-28
 
Two Dell PowerEdge R715 hosts at a remote site, joined as the Proxmox cluster `HomeCluster`. Access is only through Tailscale.
 
## Hosts
 
| | pve | pve2 |
| --- | --- | --- |
| LAN IP | 192.168.0.3/24 (vmbr0 on nic0) | 192.168.0.5/24 (vmbr0 on nic0) |
| Tailscale IP | 100.90.80.98 | 100.97.65.120 |
| Proxmox VE | 9.1.1 | 9.1.1 |
| CPU | 2 × AMD Opteron 6284 SE (16 cores each, 32 total) | 2 × AMD Opteron 6174 (12 cores each, 24 total) |
| x86-64-v2 (SSE4.2) | Yes | **No** (no SSE4.2, no AES-NI) |
| RAM | 220 GiB (about 7 GiB used) | 251 GiB (about 4 GiB used) |
| Swap | 8 GiB | None |
| NICs | 6 (only nic0 connected) | 6 (only nic0 connected) |
| NIC speed | 1 Gb/s full duplex | 1 Gb/s full duplex |
| Default gateway | 192.168.0.1 | 192.168.0.1 |
 
## Storage
 
### pve
 
| Pool | Type | Disk | Size | Use for |
| --- | --- | --- | --- | --- |
| vm-storage | LVM-thin | Samsung 870 EVO 2TB (TLC SSD) | 1.8 TB | etcd, Postgres, latency-sensitive disks |
| local-lvm | LVM-thin | Samsung 860 QVO 2TB (QLC SSD, also holds root) | 1.7 TB | Scratch and non-critical VMs only (slow sync writes; see latency table) |
| local | dir | same QVO, root LV | 96 GB | ISOs, templates, backups |
| iso-storage | dir (`/mnt/pve/iso-storage`) | Internal Dual SD card (`/dev/sda1`) | 14 GB | Small ISOs and cloud-init snippets only (SD cards are slow and wear out) |
 
Root is on the 860 QVO.
 
### pve2
 
| Pool | Type | Disk | Size | Use for |
| --- | --- | --- | --- | --- |
| local-zfs | ZFS (`rpool/data`) | 4 × Samsung 860 QVO 2TB as two striped mirrors (RAID 10), compression on, healthy | 3.5 TB | General VMs, k3s nodes on pve2 |
| local | dir | same ZFS pool | 3.5 TB (shared with local-zfs) | ISOs, templates, backups |
| vm-storage | LVM-thin | OCZ RevoDrive 3 X2 (sdm) | 219 GB | Avoid for important data |
| iso-storage | dir (`/mnt/pve/iso-storage`) | OCZ RevoDrive 3 X2 (`/dev/sdl1`) | 229 GB | ISOs and cloud-init snippets only |
 
`zpool status` reports that some pool features aren't enabled. Leave it: `zpool upgrade` is one-way and not needed.
 
**Same name, different hardware:** `vm-storage` and `iso-storage` exist on both hosts under the same name but are separate local disks, not shared storage. `vm-storage` is the fast 870 EVO on pve but an old RevoDrive on pve2. In Terraform, always pick storage per host, never assume a name means the same disk.
 
Unused: OCZ RevoDrive 3 X2 drives sdf–sdl (about 223 GB each). This model is over a decade old and has a reputation for poor reliability, so use them only for scratch data, if at all.
 
### Disk latency (etcd needs fdatasync p99 under about 10 ms)
 
Measured 2026-11-26 with no other load on the hosts.
 
| Host | Pool | Disk | p99 | p99.9 | Max | OK for etcd/Postgres? |
| --- | --- | --- | --- | --- | --- | --- |
| pve | vm-storage | 870 EVO | 3.7 ms | 8.4 ms | 19 ms | Yes |
| pve | local-lvm / root | 860 QVO | 37 ms | 158 ms | 400 ms | **No** |
| pve2 | local-zfs | 4 × 860 QVO, ZFS RAID 10 | 1.7 ms | 4.6 ms | 16 ms | Yes (re-check under load in G7) |
 
pve's single QVO stalls badly on sync writes, so nothing Linkly-related goes on `local-lvm`. pve2's ZFS mirrors spread the load and perform well, but QLC drives can slow down under long sustained writes, so watch etcd and Postgres latency there during load tests.
 
Test command (run in a directory on the pool being tested):
 
```bash
fio --rw=write --ioengine=sync --fdatasync=1 --directory=<dir> --size=22m --bs=2300 --name=etcd
```
 
## Existing VMs (not part of Linkly)
 
| ID | Name | Host | State | vCPU | RAM | Disk |
| --- | --- | --- | --- | --- | --- | --- |
| 103 | tailscale-gateway | pve | stopped | 4 (kvm64) | 4 GB | 32 GB, vm-storage |
| 105 | FCUSA | pve | stopped | 4 (host) | 8 GB | 40 GB, vm-storage |
| 106 | module0 | pve | stopped | 4 (host) | 4 GB | 32 GB, vm-storage |
| 107 | plex | pve | running | 4 (host) | 15 GB | 32 GB, vm-storage |
| 100 | ubuntu-server (template) | pve | template | 4 (host) | 4 GB | 32 GB, vm-storage; no cloud-init |
| 101 | tailscale-gateway | pve2 | stopped | 4 (kvm64) | 4 GB | 32 GB, vm-storage |
| 104 | healthcheck-vm | pve2 | stopped | 4 (host) | 4 GB | 32 GB, vm-storage |
| 102 | ubuntu-server (template) | pve2 | template | 4 (host) | 4 GB | 32 GB, vm-storage; no cloud-init |
 
If every existing VM ran at once: pve 16 vCPU / 31 GB, pve2 8 vCPU / 8 GB. Plenty of room remains on both hosts.
 
Note: powering off pve (G8 experiment) also takes Plex down.
 
## Known risks
 
- **Proxmox cluster quorum:** 2 nodes, 2 expected votes. If either host is down, the other loses quorum and can't start or change VMs. Fix: a QDevice on a small third machine.
- **k3s etcd quorum:** three server VMs on two hosts. Losing the host with two of them stops the cluster. The same third machine could run the third etcd member.
- **Mixed CPU generations:** VMs on pve2 can't use the Proxmox 9 default CPU type `x86-64-v2-AES`. Use CPU type `host` on every VM (as the existing VMs already do): storage is local to each host, so VMs won't live-migrate anyway. Inside pve2 VMs, avoid container images that require x86-64-v2 or AVX.
- **No AES-NI on pve2:** encryption is slower there. Prefer WireGuard-based options over IPsec if encrypting traffic between nodes.
- **Single 1 Gb/s NIC per host:** Proxmox cluster traffic, VM traffic and replication all share one link. Fine for this project, but large Postgres or Longhorn replication can compete with everything else.
- **QLC SSDs:** write latency can spike under sustained writes. Keep etcd and Postgres on the 870 EVO.
- **Remote site:** a hardware failure needs someone on site.
## Templates
 
Built 2026-11-26 from the official Ubuntu 24.04 LTS cloud image (`noble-server-cloudimg-amd64.img`, SHA256 checksum verified). Storage isn't shared between hosts, so each host has its own template.
 
| ID | Name | Host | Disk | Notes |
| --- | --- | --- | --- | --- |
| 9000 | ubuntu-2404-cloud | pve | vm-storage (870 EVO), 3.5 GB | Source image customized on pve |
| 9001 | ubuntu-2404-cloud-pve2 | pve2 | local-zfs, 3.5 GB | Same customized image, copied from pve |
 
Both templates have:
 
- QEMU guest agent baked into the image with `virt-customize`, and `agent: enabled=1`
- `/etc/machine-id` truncated, so every clone gets a unique ID
- a cloud-init drive (`ide2`) on the same storage as the disk
- CPU type `host`, 2 cores, 2 GB RAM (clones override these)
- `virtio-scsi-single` controller, disk with `iothread=1` and `discard=on`
- serial console (`serial0: socket`, `vga: serial0`)
Verified: a test clone of each booted, applied cloud-init (user `satad`, SSH key, DHCP), reported its IP through the guest agent, and accepted SSH logins. The pve2 clone ran correctly on the Opteron 6174. Test VMs 999 and 998 were destroyed afterwards.
 
Clones get a disk sized by Terraform; the template disk is only the 3.5 GB image.
 
**Rebuilding a template:**
 
```bash
# On pve (image customization needs libguestfs-tools, installed on pve only)
cd /root
wget https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img
wget https://cloud-images.ubuntu.com/noble/current/SHA256SUMS
sha256sum -c --ignore-missing SHA256SUMS
virt-customize -a noble-server-cloudimg-amd64.img --install qemu-guest-agent --truncate /etc/machine-id
 
qm create 9000 --name ubuntu-2404-cloud --memory 2048 --cores 2 --cpu host \
  --net0 virtio,bridge=vmbr0 --scsihw virtio-scsi-single --ostype l26 \
  --agent enabled=1 --serial0 socket --vga serial0
qm set 9000 --scsi0 vm-storage:0,import-from=/root/noble-server-cloudimg-amd64.img,iothread=1,discard=on
qm set 9000 --ide2 vm-storage:cloudinit
qm set 9000 --boot order=scsi0
qm template 9000
 
# On pve2: copy the customized image from pve, then the same commands with
# ID 9001, name ubuntu-2404-cloud-pve2 and storage local-zfs
scp root@192.168.0.3:/root/noble-server-cloudimg-amd64.img /root/
```
 
The old templates 100 and 102 (no cloud-init) are still present and unused by Linkly.
 
## IP plan
 
LAN: 192.168.0.0/24, gateway 192.168.0.1.
 
DHCP pool: was 192.168.0.3–.253, which covered nearly the whole network. Changing it to **192.168.0.11–.149** (lease time 1 day) so that .150 and up are free for static addresses. TODO: confirm the change is saved, then delete this line's TODO.
 
DHCP reservations on the router:
 
| IP | Device | MAC |
| --- | --- | --- |
| .3 | pve (server1) | D4:AE:52:E8:94:AF |
| .4 | pve iDRAC (ipmitool target) | D4:AE:52:E8:94:B7 |
| .5 | pve2 (server2) | 14:FE:B5:C7:75:F9 |
| .6 | pve2 iDRAC (ipmitool target) | 14:FE:B5:C7:76:01 |
| .7 | mac-mini-gateway | 28:CF:E9:04:F4:01 |
 
Address plan:
 
| Range | Use |
| --- | --- |
| .1 | Router |
| .2–.10 | Reserved infrastructure (see table above) |
| .11–.149 | Router DHCP pool (household devices) |
| .150–.179 | Linkly VMs, static via cloud-init (not reserved on the router) |
| .180–.199 | Spare |
| .200–.219 | MetalLB load balancer pool (G5) |
| .220–.254 | Spare |
 
IPv6: the router assigns global IPv6 addresses (SLAAC) to every VM. The router's IPv6 Inbound Firewall is enabled, WAN ping is denied, and there are no inbound rules (checked 2026-11-26), so unsolicited inbound IPv6 is blocked. Re-verify with a real test from outside once the first Linkly VM exists, and never add an inbound IPv6 rule for a Linkly VM: public traffic goes through Cloudflare Tunnel.
 
## VM placement plan
 
All Linkly VMs are created by Terraform (`deploy/terraform/proxmox/`) as full clones of the templates, in the Proxmox pool `linkly`.
 
| VM | Gate | Host | Template | vCPU | RAM | Disk | Storage | IP | Status |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| jenkins-controller | G0 | pve | 9000 | 2 | 4 GB | 40 GB | vm-storage | .150 | Created (VM 108) |
| jenkins-agent | G0 | pve2 | 9001 | 6 | 12 GB | 100 GB | local-zfs | .151 | Created (VM 109) |
| k3s-server-1 | G5 | pve | 9000 | 2 | 4 GB | 40 GB | vm-storage | .155 | Planned |
| k3s-server-2 | G5 | pve | 9000 | 2 | 4 GB | 40 GB | vm-storage | .156 | Planned |
| k3s-server-3 | G5 | pve2 | 9001 | 2 | 4 GB | 40 GB | local-zfs | .157 | Planned |
| k3s-worker-a | G5 | pve | 9000 | 8 | 32 GB | 200 GB | vm-storage | .160 | Planned |
| k3s-worker-b | G5 | pve2 | 9001 | 8 | 32 GB | 200 GB | local-zfs | .161 | Planned |
| loadgen | G7 | pve2 | 9001 | 4 | 8 GB | 20 GB | local-zfs | .170 | Planned |
 
The Postgres primary and two of the three etcd members sit on pve (faster CPU, TLC SSD). Kafka in G10 fits on the workers with plenty of RAM to spare. Terraform's variable validation rejects any VM that pairs the wrong template and storage with a host, or uses an IP outside .150–.179.
 
## Access and recovery
 
### SSH to the hosts
 
- Hosts are reached over Tailscale by their MagicDNS names: `ssh pve`, `ssh pve2`.
- Login uses the dedicated lab key `~/.ssh/id_ed25519_lab` (comment `linkly-lab`, passphrase-protected, stored in the macOS Keychain). It is used only for this lab. Password login for root still works as a fallback.
- root's `authorized_keys` is shared across the cluster (`/etc/pve/priv/authorized_keys`), so a key added on one host works on both.
- `~/.ssh/config` on the Mac:
```
Host pve pve2
    User root
    IdentityFile ~/.ssh/id_ed25519_lab
    IdentitiesOnly yes
    AddKeysToAgent yes
    UseKeychain yes
 
Host jenkins-controller
    HostName 192.168.0.150
    User satad
    ProxyJump pve
    IdentityFile ~/.ssh/id_ed25519_lab
    IdentitiesOnly yes
 
Host jenkins-agent
    HostName 192.168.0.151
    User satad
    ProxyJump pve2
    IdentityFile ~/.ssh/id_ed25519_lab
    IdentitiesOnly yes
```
 
### SSH to VMs
 
Both tailscale-gateway VMs are stopped, so the Mac can't reach the 192.168.0.x network directly. SSH jumps through the VM's host (configured above):
 
```bash
ssh jenkins-controller
ssh jenkins-agent
```
 
Every Linkly VM gets the user `satad` with the lab key, set by cloud-init from `ssh_public_key_path` in `deploy/terraform/proxmox/variables.tf`. After a VM is rebuilt, remove its old host key with `ssh-keygen -R <ip>` before connecting.
 
### Router admin page
 
The router (TP-Link-style, at 192.168.0.1) is only reachable from the LAN. Tunnel through pve:
 
```bash
ssh -L 8080:192.168.0.1:80 pve
```
 
Then open **`http://localhost:8080/webpages/login.html`** directly. Opening `http://localhost:8080/` fails because the router redirects to `http://localhost/webpages/login.html` and drops the `:8080` port. If a later redirect breaks the same way, re-add `:8080` to the address, or use a SOCKS proxy (`ssh -D 1080 pve`, then point a browser at `socks5://localhost:1080` and open `http://192.168.0.1`).
 
### Terraform access to Proxmox
 
| Item | Value |
| --- | --- |
| User | `terraform@pve` |
| API token | `terraform@pve!linkly` (privilege separation off; secret stored in a password manager, never in the repo) |
| Role | `LinklyTerraform`: VM.Allocate, VM.Audit, VM.Clone, VM.Config.CDROM, VM.Config.Cloudinit, VM.Config.CPU, VM.Config.Disk, VM.Config.HWType, VM.Config.Memory, VM.Config.Network, VM.Config.Options, VM.PowerMgmt, VM.GuestAgent.Audit, Datastore.AllocateSpace, Datastore.Audit, Pool.Audit, SDN.Use |
| Resource pool | `linkly` |
 
ACLs:
 
| Path | Role |
| --- | --- |
| `/` | PVEAuditor (read-only everywhere) |
| `/pool/linkly` | LinklyTerraform |
| `/vms/9000`, `/vms/9001` | LinklyTerraform (clone the templates) |
| `/storage/vm-storage`, `/storage/local-zfs` | LinklyTerraform |
| `/sdn/zones/localnetwork` | LinklyTerraform |
 
Verified 2026-11-26: full VM privileges on `/pool/linkly`; read-only `.Audit` privileges on Plex (`/vms/107`). The token authenticated from the Mac over Tailscale (`/api2/json/version` returned 9.1.1).
 
Using the token on the Mac (zsh):
 
```bash
read -s 'PVE_SECRET?Token secret: '
export PROXMOX_VE_API_TOKEN='terraform@pve!linkly='"$PVE_SECRET"
```
 
If the token leaks: `pveum user token remove terraform@pve linkly`, then create a new one.
 
### Other
 
- Power control: ipmitool against the iDRACs at 192.168.0.4 (pve) and 192.168.0.6 (pve2)
- On-site contact for hardware problems: TODO
- Tailscale housekeeping: remove long-offline devices from the tailnet admin console
## Changes made to the hosts
 
Kept here so the hosts can be rebuilt or audited. Proxmox keeps no record of these changes, so this list is the only one.
 
### 2026-11-26: pve
 
**Packages**
 
- Installed `fio` and its dependencies: `libgfapi0`, `libgfrpc0`, `libgfxdr0`, `libglusterfs0`, `libnfs14`, `libdaxctl1`, `libndctl6`, `libpmem1`.
- Installed `libguestfs-tools` (114 new packages). Notable side effects:
  - Upgraded 14 packages from Debian 13 point releases: `util-linux`, `util-linux-extra`, `bsdutils`, `bsdextrautils`, `eject`, `fdisk`, `libfdisk1`, `libblkid1`, `libmount1`, `mount`, `libsmartcols1`, `libuuid1`, `liblastlog2-2`, `login`.
  - Installed `mdadm`: generated `/etc/mdadm/mdadm.conf` and enabled the `mdcheck_start`, `mdcheck_continue` and `mdmonitor-oneshot` timers. No software RAID exists on this host, so these do nothing.
  - Regenerated the GRUB configuration and the initramfs for kernel `6.17.2-1-pve`.
  - Enabled `uuidd.socket`.
**Files**
 
- `/root/noble-server-cloudimg-amd64.img`: Ubuntu 24.04 cloud image, customized with `virt-customize` (QEMU guest agent installed, machine ID truncated).
- `/root/SHA256SUMS`: Ubuntu's checksum file for the image.
- `/root/mac.pub`: the Mac's public key, used for template tests.
- `/root/authorized_keys.bak`: backup of root's `authorized_keys` taken before editing it.
**Storage and VMs**
 
- Template **9000** (`ubuntu-2404-cloud`) on `vm-storage`: volumes `base-9000-disk-0` and `vm-9000-cloudinit`.
- Test VM **999** cloned from 9000, booted, tested, then destroyed with `--purge`.
- Temporary disk-test volume `vm-storage/fiotest` (2 GB, ext4, mounted at `/mnt/fiotest`): created and removed. `/root/fio-qvo` created and removed. No lasting change.
### 2026-11-26: pve2
 
**Packages**
 
- Installed `fio` and the same dependencies as on pve.
**Files**
 
- `/root/noble-server-cloudimg-amd64.img`: copied from pve (already customized).
- `/root/mac.pub`: copied from pve.
**Storage and VMs**
 
- Template **9001** (`ubuntu-2404-cloud-pve2`) on `local-zfs`: volumes `base-9001-disk-0` and `vm-9001-cloudinit`.
- Test VM **998** cloned from 9001, booted and tested. TODO: confirm it was destroyed (`qm list` on pve2 should not show 998).
- Temporary ZFS dataset `rpool/fiotest`: created and destroyed. No lasting change.
### 2026-11-26: cluster-wide (applies to both hosts)
 
- Added the Mac's personal public key (`~/.ssh/id_ed25519.pub`) to root's shared `authorized_keys` (`/etc/pve/priv/authorized_keys`).
- Created resource pool `linkly`.
- Created role `LinklyTerraform`.
- Created user `terraform@pve` and API token `terraform@pve!linkly` (privilege separation off).
- Added ACLs for `terraform@pve`: PVEAuditor on `/`; LinklyTerraform on `/pool/linkly`, `/vms/9000`, `/vms/9001`, `/storage/vm-storage`, `/storage/local-zfs` and `/sdn/zones/localnetwork`.
### 2026-11-28: cluster and VMs
 
- Created VMs **108** (`jenkins-controller`, pve, `vm-storage`, 192.168.0.150) and **109** (`jenkins-agent`, pve2, `local-zfs`, 192.168.0.151) with Terraform, as full clones of templates 9000 and 9001 in pool `linkly`. Checked: cloud-init finished, root filesystems grown to 38 GB and 96 GB, static IPs, internet access. Terraform drift check clean.
- Switched lab SSH access to the new key `~/.ssh/id_ed25519_lab`: added it to root's shared `authorized_keys`, removed the previous personal key, and rebuilt VMs 108 and 109 so they trust only the new key. Verified the previous key is rejected by pve, pve2 and both VMs.
- Deleted `/root/mac.pub` on pve and pve2.
### 2026-11-26: router (192.168.0.1)
 
- DHCP pool changed from .3–.253 to .11–.149 (see IP plan; TODO: confirm saved).
- IPv6 inbound firewall reviewed: enabled, WAN ping denied, no rules. No change made.
### Cleanup candidates
 
Safe to delete once both templates are confirmed working:
 
- `/root/noble-server-cloudimg-amd64.img` and `/root/SHA256SUMS` on pve, and the image on pve2 (keep them if you expect to rebuild the templates soon)
- `/root/authorized_keys.bak` on pve
To verify no test VMs are left behind, run `qm list` on both hosts: 998 and 999 should not appear.
 