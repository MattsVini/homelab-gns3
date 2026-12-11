# GNS3 Lab — two Debian VMs talking over a virtual cable

A small, fully virtual network lab I built in **GNS3** on my Linux PC.
Nothing here is physical: GNS3 draws the network and QEMU/KVM runs the machines.

The lab is created from scratch by scripts that call the GNS3 REST API. This README documents
the topology, how to run it, the tests, and every problem I hit with its cause and fix.

```
 pc1 (Debian 13)  e0 ───── GNS3 link ───── e0  pc2 (Debian 13)
 10.0.0.1/24                                   10.0.0.2/24
```

The "cable" is a UDP tunnel between the two VMs, joined by `ubridge`.
The VMs have **no** internet access and can't reach the host: they only talk to each other.

## Components

| Component | Role |
|---|---|
| `gns3server` 3.1.0a5 | Controls the project, the VMs and the links (REST API on `127.0.0.1:3080`) |
| `ubridge` 1.3.0 (AUR) | Joins the VMs' UDP tunnels, which is what forms the link |
| QEMU/KVM | Runs the VMs |
| Debian 13 genericcloud | VM operating system (official Debian cloud image) |
| cloud-init (`cidata` ISO) | First boot: creates the `lab` user, sets the static IP and `/etc/hosts` |

**Host:** CachyOS (Arch-based), QEMU 11.1.3, KVM enabled.

## How it works

1. The GNS3 server runs locally and is driven through its REST API (v3).
2. A project is created with two QEMU nodes (`pc1` and `pc2`) and one link between their `e0` interfaces.
3. Each VM boots the Debian cloud image plus a small cloud-init ISO with its own user, IP and hostname.
4. GNS3 creates a UDP tunnel for each VM network card, and `ubridge` stitches both tunnels together.
5. Traffic on the link can be captured from GNS3 and read with Wireshark / `tshark`.

## How to run

Requirements: `gns3-server`, `ubridge` (AUR), QEMU/KVM, `xorriso`, and the Debian 13 genericcloud image.

```bash
cp secrets/lab.env.example secrets/lab.env            # fill in the passwords
cp gns3_server.conf.example gns3_server.conf
# in cloud-init/pc*/user-data: put your password hash (mkpasswd -m sha-512) and SSH public key

scripts/servidor.sh iniciar     # start the GNS3 server on 127.0.0.1:3080
scripts/criar-lab.sh            # create project, pc1, pc2, the link, and boot the VMs
scripts/testar.sh               # ping, web page and SSH from pc1 to pc2 (~2 min)
scripts/servidor.sh parar       # stop everything
```

| File | What it does |
|---|---|
| `scripts/api.sh` | Logs in to the GNS3 API v3 and calls any endpoint: `scripts/api.sh GET /projects` |
| `scripts/criar-lab.sh` | Builds the cloud-init ISOs, creates the project, both nodes and the link, starts the VMs |
| `scripts/testar.sh` | Logs in through the serial consoles and runs the tests |
| `scripts/console.py` | Sends commands to a VM's telnet console and prints the output |
| `scripts/servidor.sh` | Starts, stops or checks the GNS3 server |
| `cloud-init/pc1`, `cloud-init/pc2` | User, static IP, hostname and `/etc/hosts` for each VM |

Script comments are in Portuguese.

## Tests

| Test | Result |
|---|---|
| `ping pc2` from pc1 | 0% packet loss, ~0.6 ms |
| Web page: `python3 -m http.server` on pc2, `curl` from pc1 | Page served over the GNS3 link |
| `ssh lab@pc2` from pc1 | Connected, coming from 10.0.0.1 |
| Packet capture on the link (GNS3 → `tshark`) | 332 packets between 10.0.0.1 and 10.0.0.2: HTTP `GET /` → `200 OK`, plus the SSH session |
| Rebuilding the lab from zero in a new project | Same tests passed |

## Problems I hit (and how I solved them)

### 1. `uBridge is not available` — the VMs won't start

```
ERROR Compute node error: uBridge is not available, path doesn't exist, or you just
      installed GNS3 and need to restart your user session to refresh user permissions.
```

- **What it means:** GNS3 creates a UDP tunnel for each VM network card and uses `ubridge` to join them.
  Without it, no VM with a link can start.
- **Cause:** the `gns3-server` package on CachyOS doesn't pull `ubridge` as a dependency, and it isn't in
  the official repositories, only in the AUR.
- **Fix:** `yay -S ubridge` (**without** `sudo`). The package gives the binary the
  `cap_net_admin,cap_net_raw` capabilities it needs. My first attempt failed with "package not found"
  because the AUR isn't visible to plain `pacman`.

### 2. `No bootable device` — the hardest one to find

- **Symptom:** GNS3 says the VM is started, but the console shows nothing, and the QEMU process uses only ~35 MB.
- **Investigation:** in the QEMU command line (`/proc/<pid>/cmdline`) the disk appeared as
  `-drive ...,if=none,id=drive0`, but **no** `-device` used `drive0`. A `screendump` from the QEMU monitor
  showed the VM screen:

![QEMU screen: Boot failed, No bootable device](docs/no-bootable-device.png)

- **Cause:** in GNS3 3.1.0a5, a QEMU node created through the API without a template gets
  `hda_disk_interface: none`. The disk is attached to nothing. And since the BIOS messages go to the
  VGA screen, not to the serial console, the console stays blank.
- **Fix:** set `"hda_disk_interface": "virtio"` with the node stopped. After that: `pc1 login:`.
- **Lesson:** when the console is silent, look at the VM's **command line** and its **screen**.

### 3. Telnet console refuses connections

- **Symptom:** `telnet 127.0.0.1 5000` → `Connection refused`; only QEMU's internal ports were listening.
- **Cause (likely):** leftover state from the earlier failed start (problem 1). After rebuilding the lab
  from zero, the console opened normally.
- **Fix:** `POST /v3/projects/<id>/nodes/<id>/console/reset` on each node.

### 4. `cloud-init status: error` — my YAML mistake

```
('runcmd', TypeError('Failed to shellify [{'echo "pc1 ready': '$(ip -br addr)" > /dev/ttyS0'}] ...
WARNING: cloud-config failed schema validation!
```

- **Cause:** in YAML, "colon + space" means `key: value`, so my `echo "pc1 ready: ..."` line became a
  dictionary instead of a command.
- **Impact:** only the final message failed; user, password, IP and `/etc/hosts` were applied.
- **Fix:** write the command as a list: `- [ sh, -c, "echo pc1 ready - $(hostname -I) > /dev/ttyS0" ]`.
- **Lesson:** validate with `cloud-init schema` (or a YAML parser) **before** booting.

### 5. SSH `Permission denied (publickey,password)`

- **Cause:** I tested with `BatchMode=yes`, which forbids typing a password, and pc1 has no private key.
  Not a bug: the test was wrong.
- **Fix:** `ssh lab@pc2` and type the password.

### 6. Harmless warnings from GNS3 3.1 alpha

| Warning | Meaning |
|---|---|
| `.md5sum: could not detect image type` | GNS3 creates a checksum file next to each image and then tries to read it as an image |
| `Docker connection error ... docker.sock` | On project stop/delete, GNS3 tries to clean Docker containers even with no Docker nodes |
| `AI Copilot / MCP dependencies not installed` | Optional GNS3 features not installed |

## Summary

| # | Problem | Source | Blocking? |
|---|---|---|---|
| 1 | `uBridge is not available` | Missing dependency in the distro package | Yes |
| 2 | `No bootable device` | GNS3 alpha (`hda_disk_interface: none`) | Yes |
| 3 | Console refused | GNS3, after the earlier failure | Medium |
| 4 | `cloud-init status: error` | My YAML | No |
| 5 | SSH `Permission denied` | Wrong test | No |
| 6 | Warnings | GNS3 alpha | No |

## Stack

GNS3 3.1 · QEMU/KVM · ubridge · Debian 13 · cloud-init · Wireshark/tshark · CachyOS (Arch Linux)

## Related

- [homelab](https://github.com/MattsVini/homelab) — a bigger virtual lab on KVM/libvirt with a Debian router, LAN/DMZ/WAN and firewall rules.
