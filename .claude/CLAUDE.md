# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

This repository contains automated bash scripts for setting up and managing a WireGuard VPN server on AWS using Amazon Linux 2023 on ARM-based t4g.micro instances. The scripts handle everything from AWS resource provisioning to VPN client management.

## Architecture

### Two-Phase Setup Architecture

1. **Local AWS Provisioning Phase** (aws-create-*.sh scripts)
   - Run from local machine with AWS CLI configured
   - Creates security groups, EC2 instances, allocates Elastic IPs
   - Optionally creates Route53 DNS records
   - Exports environment variables for subsequent scripts

2. **Remote Server Configuration Phase** (initial.sh, install.sh, etc.)
   - Run on the EC2 instance after SSH connection
   - Installs WireGuard packages and dependencies
   - Configures networking, iptables, and systemd services
   - Manages VPN client configurations

### Key Design Patterns

- **State Files in /etc/wireguard/**: Server configuration stores state in .var files (endpoint.var, dns.var, vpn_subnet.var, last_used_ip.var, wan_interface_name.var). These files persist configuration between script runs and enable stateful client IP allocation.

- **Template-Based Config**: wg0.conf.def serves as the base template; wg0.conf is the active config. The reset.sh script restores wg0.conf from wg0.conf.def.

- **EC2 Metadata Integration**: Scripts use IMDSv2 token-based authentication to fetch instance metadata (public/private IPs, network interfaces) rather than hardcoding values.

- **SSH on Port 443**: Configured to run SSH on port 443 (configurable) to bypass restrictive firewalls, with hardened security settings in etc/ssh/sshd_config.d/10-wireguard.conf.

## Common Commands

### AWS Resource Management (run locally)

```bash
# Set required environment variables
export AWS_PAGER=""
export AWS_DEFAULT_REGION=eu-central-1
export AWS_PROFILE=default
export DOMAIN_NAME="your-domain.com"  # Must exist in Route53

# Create all AWS resources (security group, EC2 instance, Elastic IP)
source aws-create-resources.sh

# Optional: Create Route53 DNS record
source aws-create-route53-record.sh
```

**Important**: Use `source` (not `./`) to run aws-create-*.sh scripts so exported variables persist in the shell.

### Server Installation (run on EC2 instance)

```bash
# Clone repository on EC2 instance
git clone https://github.com/thomaswitt/wireguard_aws.git

# Initial setup: copies SSH configs, runs remove.sh then install.sh, reboots
sudo UNATTENDED="true" ./initial.sh

# Manual installation without reboot
sudo ./install.sh
```

**UNATTENDED mode**: Set `UNATTENDED="true"` to skip interactive prompts and use defaults.

### Client Management

```bash
# Add new VPN client (generates config + QR code)
sudo ./add-client.sh [client-name]

# List all clients with QR codes
sudo bash -c 'for file in $(ls -1 /etc/wireguard/clients); do echo $file; qrencode -t ansiutf8 </etc/wireguard/clients/$file/$file.conf; echo; done'

# Reset all clients (removes client data, stops server)
sudo ./reset.sh

# Complete removal of WireGuard
sudo ./remove.sh
```

### Testing and Verification

```bash
# Check WireGuard service status
sudo systemctl status wg-quick@wg0

# View active connections
sudo wg show

# Test SSH configuration without restarting
sudo sshd -T -f /etc/ssh/sshd_config

# Check IP forwarding
sysctl net.ipv4.ip_forward net.ipv4.conf.all.forwarding
```

## Script Dependencies

- **initial.sh** → calls remove.sh → install.sh → reboot
- **aws-create-resources.sh** → must run before aws-create-route53-record.sh
- **install.sh** → creates wg0.conf.def template and .var state files
- **add-client.sh** → requires install.sh to have run first (needs .var files)
- **reset.sh** → restores wg0.conf from wg0.conf.def template

## OpenSSH Version and Security

### Current Status (as of January 2025)

**Version**: Amazon Linux 2023 ships with OpenSSH 8.7p1 (released August 2021)

**Upgrade Status**:
- OpenSSH 9.x is NOT yet available in official AL2023 repositories
- Active GitHub issue requesting upgrade: [amazonlinux/amazon-linux-2023#894](https://github.com/amazonlinux/amazon-linux-2023/issues/894)
- AWS treats OpenSSH as a "core package" supported for AL2023's lifetime

**Security Considerations**:
- OpenSSH 8.7 has one known CVE (CVE-2021-41617, fixed in 8.8) affecting AuthorizedKeysCommand
- Missing modern features: post-quantum KEX (mlkem768x25519-sha256), DSA removal, performance improvements
- Current SSH configs use modern algorithms compatible with 8.7 (curve25519, ChaCha20-Poly1305, AEAD ciphers)

**Upgrade Options**:
1. **Wait for AWS** (recommended): Monitor AL2023 updates for official OpenSSH 9.x release
2. **Compile from source** (advanced): README.md lines 122-136 show OpenSSH 9.9p1 compilation instructions
   - ⚠️ Requires `--with-systemd` flag for proper systemd integration
   - ⚠️ Manual security update responsibility
   - ⚠️ May lose AWS support for SSH-related issues
   - ⚠️ Test on alternate port (2222) before switching from port 443/22

**Monitoring**:
```bash
# Check for OpenSSH updates
dnf list updates openssh

# Current version
ssh -V
```

## Important Configuration Details

### Security Group Ports

- TCP 22, 443: SSH (IPv4 + IPv6)
- UDP 443: WireGuard VPN
- UDP 60000-61000: mosh (optional mobile shell)
- ICMP: ping

### IP Allocation Strategy

- Server uses AWS instance's private IP as VPN address
- Clients receive sequential IPs from same /24 subnet
- Counter stored in /etc/wireguard/last_used_ip.var
- Client configs stored in /etc/wireguard/clients/[username]/

### Network Configuration

- Uses IMDSv2 to fetch metadata: `TOKEN=$(curl -s --request PUT "http://169.254.169.254/latest/api/token" --header "X-aws-ec2-metadata-token-ttl-seconds: 3600")`
- Automatically detects primary network interface via `networkctl`
- Configures NAT masquerading via iptables PostUp/PostDown hooks

## File Structure

```
wireguard_aws/
├── aws-create-resources.sh        # Creates security group, EC2, Elastic IP
├── aws-create-route53-record.sh   # Creates DNS A record
├── initial.sh                     # Orchestrates remove.sh + install.sh + reboot
├── install.sh                     # Main installation script
├── add-client.sh                  # Add VPN clients
├── reset.sh                       # Remove all clients, keep server config
├── remove.sh                      # Complete WireGuard removal
└── etc/
    ├── issue.net                  # SSH login banner
    └── ssh/
        ├── rc                     # Displays metadata on SSH login
        └── sshd_config.d/10-wireguard.conf  # Hardened SSH config
```

## Editing Guidelines

- All scripts require root/sudo (check `$EUID -ne 0`)
- Use `read_input` function in install.sh for interactive prompts with defaults
- Maintain backward compatibility with .var state files format
- Test with `UNATTENDED="true"` for automated deployments
- Preserve IMDSv2 token pattern when fetching metadata
- Follow existing patterns for iptables rules in wg0.conf template

### SSH Configuration Updates

- SSH configs in etc/ssh/ are optimized for OpenSSH 8.7+ (current AL2023 version)
- All DSA and SHA-1 based algorithms have been removed (insecure)
- Configs use modern algorithms: curve25519, ChaCha20-Poly1305, AES-GCM, Ed25519
- Test config changes before deployment: `sudo sshd -T -f /etc/ssh/sshd_config`
- Configs are forward-compatible with OpenSSH 9.x when AWS releases it
