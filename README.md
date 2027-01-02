# 🔒 AdUnCrypt - Privacy-Focused DNS Stack

![AdGuard Home](https://img.shields.io/badge/AdGuard%20Home-v1.0.3-green?logo=adguard)
![Build Status](https://img.shields.io/github/actions/workflow/status/iggstatic/aduncrypt/publish.yml?branch=master&label=Build&logo=github)
![License](https://img.shields.io/github/license/iggstatic/aduncrypt?logo=gnu)
![Multi-Arch](https://img.shields.io/badge/platform-linux%2Famd64%20%7C%20linux%2Farm64%20%7C%20linux%2Farm%2Fv7-blue?logo=docker)
![DNS Flow](https://img.shields.io/badge/DNS%20Flow-AdGuard%20→%20Unbound%20→%20DNSCrypt-blue)
![Privacy](https://img.shields.io/badge/Privacy-ODoH%20Enabled-green)
![Platform](https://img.shields.io/badge/Platform-Raspberry%20Pi%20Ready-orange)

A containerized DNS privacy solution combining [AdGuard Home](https://github.com/AdguardTeam/AdGuardHome), [Unbound](https://nlnetlabs.nl/projects/unbound/about/), and [DNSCrypt-proxy](https://github.com/DNSCrypt/dnscrypt-proxy) for enhanced privacy and ad-blocking. This project was inspired by [AdGuard-WireGuard-Unbound-DNScrypt](https://github.com/trinib/AdGuard-WireGuard-Unbound-DNScrypt). The goal is to streamline the original multi-step manual installation into a single, easy-to-deploy container while maintaining compatibility with standard AdGuard Home volume mappings.

## ✨ Features

- **Ad & tracker blocking** with AdGuard Home
- **DNS caching and DNSSEC validation** via [Unbound](https://nlnetlabs.nl/projects/unbound/about/), with the root trust anchor kept up to date automatically (RFC 5011)
- **Encrypted DNS** through DNSCrypt-proxy with ODoH ([Oblivious DNS-over-HTTPS](https://github.com/DNSCrypt/dnscrypt-proxy/wiki/Oblivious-DoH))
- **Anonymized routing** through relay servers so the upstream resolver never sees your IP address
- **Ready-to-deploy** as a systemd service with Podman Quadlet, or with Docker/Podman Compose

## 🚀 Quick Start

### Prerequisites

Install Podman, plus `curl` to fetch the service file and `dig` for testing:

```bash
sudo apt install dnsutils curl podman
```

AdUnCrypt runs as a systemd user service through [Podman Quadlet](https://docs.podman.io/en/latest/markdown/podman-systemd.unit.5.html), which needs Podman 4.4 or later (`podman --version`). Debian 13 and Raspberry Pi OS Trixie ship a recent enough version. On an older Podman, on Docker, or on a host without systemd, see [Alternative: Docker or Compose](#alternative-docker-or-compose).

### System Configuration

1. **Enable privileged port binding** (required for DNS port 53):
   By default, rootless Podman doesn't allow exposing a privileged port (<1024). Unless you are happy to use an unconventional DNS port to avoid an error, run:

```bash
echo "net.ipv4.ip_unprivileged_port_start=53" | sudo tee /etc/sysctl.d/20-dns-privileged-port.conf
```

2. **Apply changes**

```bash
sudo sysctl --system
```

3. **Enable lingering**, so that the service starts at boot and keeps running after you log out:

```bash
sudo loginctl enable-linger $USER
```

### Deployment

Install the Quadlet file and start the service:

```bash
# Install the Quadlet file
mkdir -p ~/.config/containers/systemd
curl -fsSL -o ~/.config/containers/systemd/aduncrypt.container \
  https://raw.githubusercontent.com/iggstatic/aduncrypt/master/aduncrypt.container

# Let systemd pick it up and start the service. The first start downloads
# the image, which can take a few minutes
systemctl --user daemon-reload
systemctl --user start aduncrypt.service

# Enable auto-updates
systemctl --user enable --now podman-auto-update.timer
```

All settings and data live in `~/.local/share/aduncrypt`. The service creates it on first start and the container puts its default Unbound and DNSCrypt-proxy configs there.

> [!NOTE]
> Only the entrypoint runs as root inside the container. AdGuard Home, Unbound and DNSCrypt-proxy each run as their own unprivileged user, the Quadlet file drops every capability the entrypoint does not need, and the image's filesystem is mounted read-only apart from the volumes. As part of this the entrypoint changes the owner of `~/.local/share/aduncrypt/conf` and `~/.local/share/aduncrypt/work` to the container's `adguard` user. Under rootless Podman that shows up on the host as one of your sub-UIDs. Use `podman unshare ls -l ~/.local/share/aduncrypt` or `podman unshare chown -R root:root ~/.local/share/aduncrypt` if you need to edit the files directly (`root` inside `podman unshare` is your own user).

### Initial Setup

1. **Access AdGuard Home** at `http://<host-ip>:3000`, replacing `<host-ip>` with `localhost` if you’re running AdUnCrypt locally
2. **Follow the setup wizard** - when asked which interface to listen on, keep **All interfaces**
3. **Close port 3000**, which only the wizard uses: delete the `PublishPort=3000:3000/tcp` line from `~/.config/containers/systemd/aduncrypt.container`, then run `systemctl --user daemon-reload` and `systemctl --user restart aduncrypt.service`

### Configure AdGuard Home

1. In **Settings** → **DNS settings**, replace everything in **Upstream DNS servers** with the Unbound resolver:

   - `127.0.0.1:5053`

   Unbound caches, validates DNSSEC and forwards to DNSCrypt-proxy, which sends the query out over ODoH.

2. Keep the default **Load-balancing** upstream mode (don't enable **Parallel requests**, otherwise queries bypass Unbound's cache).
3. Leave **Fallback DNS servers** empty. Adding DNSCrypt-proxy (`127.0.0.1:5353`) here would keep DNS working if Unbound ever hangs, but those answers would silently skip DNSSEC validation and DNS rebinding protection. The container restarts itself if Unbound exits, and under Quadlet the healthcheck restarts it if Unbound hangs, so a short outage is preferable to an unvalidated answer.
4. **Bootstrap DNS servers** can be left empty — it is only used to resolve hostnames of encrypted upstreams and the upstream above is an IP address.
5. Under **Private reverse DNS servers** enter your router's IP address (e.g. `192.168.1.1`) so client names show up in the query log. By default AdGuard Home sends reverse lookups for LAN addresses to the container's system resolver, which points back at the host and therefore at AdGuard Home itself. AdGuard Home detects the loop and answers NXDOMAIN, so client names never resolve. If your router does not answer reverse lookups (test with `dig -x <client-ip> @<router-ip>`), untick **Use private reverse DNS resolvers** instead.
6. Enable **DNSSEC** in **DNS server configuration**. Validation is done by Unbound; this just passes the result on to clients.
7. Uncheck **Enable cache** or set **DNS cache size** to `0` (caching is handled by Unbound)
8. Add blocklists in **Filters** → **DNS blocklists**:
   - [Blocklists and Allowlists Sources](https://github.com/T145/black-mirror)

### Host System DNS Configuration

Point the host itself at AdGuard Home. How depends on which service manages `/etc/resolv.conf`, which its first line tells you:

```bash
head -1 /etc/resolv.conf
```

Follow only the one of the three sections below that matches.

#### NetworkManager (Raspberry Pi OS Bookworm and later, most desktop distributions)

```bash
# Find the active connection name, e.g. "Wired connection 1"
nmcli connection show

# Use only AdGuard Home and stop DHCP from adding the router's DNS next to it
sudo nmcli connection modify "Wired connection 1" ipv4.dns 127.0.0.1 ipv4.ignore-auto-dns yes
sudo nmcli connection up "Wired connection 1"
```

#### systemd-resolved (Ubuntu and derivatives)

```bash
sudo nano /etc/systemd/resolved.conf
# Set:
# DNS=127.0.0.1
# DNSStubListener=no
sudo systemctl restart systemd-resolved

# If /etc/resolv.conf still points at the stub (127.0.0.53), switch the
# symlink to the file systemd-resolved writes from the DNS= setting above:
sudo ln -sf /run/systemd/resolve/resolv.conf /etc/resolv.conf
```

#### dhcpcd (Raspberry Pi OS Bullseye and older)

Add `static domain_name_servers=127.0.0.1` to `/etc/dhcpcd.conf` and reboot.

#### Verify

Whichever path you took, `/etc/resolv.conf` should now contain only `nameserver 127.0.0.1`, and a lookup should succeed through it:

```bash
cat /etc/resolv.conf
dig google.com
```

### Alternative: Docker or Compose

The repo also has a compose file, for Docker, for a Podman older than 4.4 and for hosts without systemd. It runs the same image, but keeps everything beside `compose.yaml` in the clone instead of in `~/.local/share/aduncrypt`. Install `git` and `podman-compose` (or Docker), then:

```bash
git clone https://github.com/iggstatic/aduncrypt.git
cd aduncrypt
podman-compose up -d
```

The rest of the setup is the same. To close port 3000 afterwards, comment it out in `compose.yaml` and run `podman-compose up -d` again.

> [!NOTE]
> Under rootless Podman a compose container needs a manual `podman-compose up -d` after a reboot. Compose also does not restart a container that only fails its healthcheck (the Quadlet file does, via `HealthOnFailure=kill`); the entrypoint restarts the whole stack if any service exits, which covers the common failures.

<details>
<summary><b>Using Docker?</b></summary>

The compose file works unchanged with `docker compose`, and the port 53 sysctl step is not needed on rootful Docker. Rootful Docker runs container root as real host root, though. Prefer [rootless Docker](https://docs.docker.com/engine/security/rootless/) or enable [`userns-remap`](https://docs.docker.com/engine/security/userns-remap/) so the container gets the same user-namespace isolation rootless Podman provides by default.

</details>

### Verify everything is working

```bash
# Check service status
systemctl --user status aduncrypt.service

# Check container is running
podman ps

# View container logs
podman logs -f aduncrypt

# Test DNS resolution
dig @127.0.0.1 google.com

# Test DNSSEC validation: a signed domain must return the "ad" flag,
# a badly signed one must return "status: SERVFAIL" with no answer
dig @127.0.0.1 cloudflare.com +dnssec | grep flags
dig @127.0.0.1 dnssec-failed.org | grep status

# Check the root trust anchor: the root zone is signed with key 38696 from
# October 2026, so that tag must be listed (the container logs it at start)
podman exec aduncrypt grep -o 'id = [0-9]*' /var/lib/unbound/root.key

# Test auto-update capability
podman auto-update --dry-run

# Monitor systemd logs
journalctl --user-unit=aduncrypt.service -b
```

## 🧪 Verification

Test your DNS setup with these tools:

- [1.1.1.1 Help](https://1.1.1.1/help) - Basic connectivity test
- [BrowserLeaks DNS](https://browserleaks.com/dns) - Should show Cloudflare or Scaleway (crypto.sx), never your ISP
- [DNSCheck Tools](https://dnscheck.tools/) - Comprehensive DNS analysis

## 📊 Ports

### Default Ports

| Port | Protocol | Service  | Description                             |
| ---- | -------- | -------- | --------------------------------------- |
| 53   | TCP/UDP  | DNS      | Primary DNS resolver                    |
| 80   | TCP      | HTTP     | AdGuard Home web panel                  |
| 3000 | TCP      | HTTP     | Initial setup **(disable after setup)** |
| 5053 | TCP/UDP  | Internal | Unbound DNS resolver                    |
| 5353 | TCP/UDP  | Internal | DNSCrypt-proxy                          |

### Optional Ports

The following ports are not published by default. Add them to `~/.config/containers/systemd/aduncrypt.container` with `PublishPort=` lines as needed, or uncomment them in `compose.yaml`:

| Port | Protocol | Service       | Description                   |
| ---- | -------- | ------------- | ----------------------------- |
| 443  | TCP/UDP  | HTTPS         | AdGuard Home web panel HTTPS  |
| 784  | UDP      | DNS-over-QUIC | Modern encrypted DNS protocol |
| 853  | TCP      | DNS-over-TLS  | Encrypted DNS over TLS        |
| 67   | UDP      | DHCP Server   | Dynamic IP assignment         |
| 68   | UDP      | DHCP Client   | DHCP client responses         |

The DHCP server also needs raw sockets. Add `NET_RAW` to `AddCapability=` in the Quadlet file (or uncomment it under `cap_add` in `compose.yaml`) and the entrypoint passes it on to AdGuard Home.

## 🔧 Customization

Unbound forwards all queries to `dnscrypt-proxy`, which is configured to use Cloudflare's and crypto.sx's [Oblivious DNS-over-HTTPS](https://github.com/DNSCrypt/dnscrypt-proxy/wiki/Oblivious-DoH) targets via public ODoH relays. All settings are in `~/.local/share/aduncrypt`:

- **`unbound/unbound.conf`** - Unbound DNS resolver settings. To forward straight to a public DNS-over-TLS resolver instead of DNSCrypt-proxy, see the commented examples in the `forward-zone` section.
- **`dnscrypt/dnscrypt-proxy.toml`** - DNSCrypt-proxy configuration. To use a different ODoH server or relay, edit `server_names` and `routes`.
- **`conf`** - AdGuard Home configuration
- **`work`** - AdGuard Home data

Edit the Unbound or DNSCrypt-proxy config and restart the service with `systemctl --user restart aduncrypt.service` to apply it.

> [!NOTE]
> The container writes its default `unbound.conf` and `dnscrypt-proxy.toml` only when the file does not exist, and never touches them afterwards. Improvements to the defaults in later releases therefore do not reach an existing install. To take them, compare your file with the one in this repo, or delete it and restart the service to get the current default.

The Quadlet file hardcodes `~/.local/share`. If you set `XDG_DATA_HOME` to something else, change the paths in it to match.

Under compose the same files and directories live in the clone instead: `unbound/unbound.conf`, `dnscrypt/dnscrypt-proxy.toml`, `adguard/opt-adguard-conf` and `adguard/opt-adguard-work`. Edit them there and run `podman-compose restart`.

## 📝 Attribution

This project is inspired by and builds upon:

- [AdGuard-WireGuard-Unbound-DNScrypt](https://github.com/trinib/AdGuard-WireGuard-Unbound-DNScrypt) by trinib - Original comprehensive DNS privacy setup
- [adguard-unbound](https://github.com/lolgast1987/adguard-unbound) by lolgast1987 - Containerization approach

AdUnCrypt aims to make the original's excellent privacy-focused DNS configuration accessible through simplified container deployment.

## 🔗 Related Projects

- [AdGuard Home](https://github.com/AdguardTeam/AdGuardHome)
- [Unbound](https://nlnetlabs.nl/projects/unbound/about/)
- [DNSCrypt-proxy](https://github.com/DNSCrypt/dnscrypt-proxy)
