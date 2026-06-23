# frp-wsl-tunnel

Reliable remote access to WSL2 machines behind NAT/CGNAT, using **frp over port 443**.

## Why

- **autossh breaks** when outbound port 22 is blocked by corporate/ISP firewalls
- **WSL2 mirrored mode** loses default route after IP changes
- **frp on port 443** looks like HTTPS traffic, bypasses most firewalls
- **systemd auto-restart** survives reboots, WiFi drops, and network changes

## Architecture

```
Desktop WSL (frpc) ──TCP 443──→ Cloud VPS (frps)
    │                              │
    │                    ┌─────────┼─────────┐
    │                    ↓                   ↓
    │              ￿0.0.0.0:18822    127.0.0.1:8080
    │              (SSH jump)        (web, local only)
    │
    ├── sshd :19000
    └── web :8080
```

## Quick Start

### 1. Cloud VPS — install frps

```bash
# Download frp (replace version as needed)
curl -sL https://github.com/fatedier/frp/releases/download/v0.61.2/frp_0.61.2_linux_amd64.tar.gz | tar xz
sudo cp frp_0.61.2_linux_amd64/frps /opt/frp/

# Generate token
TOKEN=$(openssl rand -hex 16)

# Config
sudo tee /opt/frp/frps.toml << EOF
bindPort = 443
auth.token = "$TOKEN"
log.to = "/var/log/frps.log"
log.level = "info"
log.maxDays = 7
EOF

# systemd service
sudo tee /etc/systemd/system/frps.service << 'EOF'
[Unit]
Description=frp Server
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=/opt/frp/frps -c /opt/frp/frps.toml
Restart=always
RestartSec=10
LimitNOFILE=65536

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable --now frps
```

> VPS firewall must allow TCP 443 inbound. Also open any proxy ports (e.g. 18822).

### 2. WSL machine — install frpc

```bash
# Copy frpc binary from VPS (or download directly if internet works)
scp root@<vps-ip>:/opt/frp/frps /tmp/frpc  # adjust path
# Actually: scp /opt/frp/frpc from VPS
sudo cp /tmp/frpc /opt/frp/frpc

# Config (replace <vps-ip> and <token>)
sudo tee /opt/frp/frpc.toml << EOF
serverAddr = "<vps-ip>"
serverPort = 443
auth.token = "<token>"

[[proxies]]
name = "ssh"
type = "tcp"
localIP = "127.0.0.1"
localPort = 19000
remotePort = 18822

[[proxies]]
name = "web"
type = "tcp"
localIP = "127.0.0.1"
localPort = 8080
remotePort = 8080
EOF

# systemd service
sudo tee /etc/systemd/system/frpc.service << 'EOF'
[Unit]
Description=frp Client
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=/opt/frp/frpc -c /opt/frp/frpc.toml
Restart=always
RestartSec=10
LimitNOFILE=65536

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable --now frpc
```

### 3. Fix WSL2 mirrored mode route loss

WSL2 mirrored networking sometimes loses the default route after IP changes. Install a self-healing oneshot service:

```bash
sudo tee /opt/fix-route.sh << 'EOF'
#!/bin/bash
sleep 5
ip route add default via $(ip route | grep default | awk '{print $3}') dev eth1 2>/dev/null || true
EOF
sudo chmod +x /opt/fix-route.sh

sudo tee /etc/systemd/system/fix-route.service << 'EOF'
[Unit]
Description=Fix default route after network change
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/opt/fix-route.sh
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable fix-route
```

### 4. Access

```bash
# SSH to WSL through VPS jump
ssh -p 18822 -J root@<vps-ip> user@127.0.0.1

# Web app through VPS (if proxied)
curl http://<vps-ip>:8080

# Or from your dev machine with local forward
ssh -L 8080:127.0.0.1:8080 root@<vps-ip> -N
# then open http://localhost:8080
```

## WSL Auto-Start on Windows Boot

`scripts/wsl-auto-start.ps1` — PowerShell script to keep WSL alive.
Create a Windows Scheduled Task (not SYSTEM account; use real user with S4U logon):

```powershell
# Action: Start a program
# Program: wsl.exe
# Arguments: -d Ubuntu -- sudo nohup sleep 999999
# Trigger: At system startup
```

## Why Port 443

- Almost never blocked by outbound firewalls
- Looks like HTTPS to DPI (Deep Packet Inspection)
- frp's binary protocol over TCP is indistinguishable from regular TLS at the port level
- Survives corporate WiFi, hotel networks, and ISP-level filtering

## Troubleshooting

| Symptom | Fix |
|---------|-----|
| WSL can't reach internet after IP change | `sudo ip route add default via <gateway> dev eth1` |
| frpc won't connect | Check VPS firewall allows 443; check token matches |
| Tunnel works but Windows no internet | `netsh interface ip set dns "Wi-Fi" static 223.5.5.5` |
| WSL didn't start after reboot | Check Task Scheduler uses real user account, not SYSTEM |

## vs autossh

| | autossh | frp |
|------|------|------|
| Port | 22 (often blocked) | 443 (rarely blocked) |
| Protocol | SSH (DPI-visible) | Binary TCP |
| Multi-port | Manual -R per port | Config file, one connection |
| Dashboard | None | Built-in |
| Reconnect | Polling-based | Heartbeat-based |
