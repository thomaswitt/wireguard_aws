# Repository Guidelines

This repository automates provisioning and maintaining a WireGuard endpoint on Amazon Linux 2023. Scripts assume an EC2 t4g.micro instance with root access via sudo; adjust paths if you run as another user.

## Project Structure & Module Organization
- Root directory holds operational scripts (`initial.sh`, `install.sh`, `add-client.sh`, `remove.sh`, `reset.sh`) that must be run on the instance.
- AWS helper scripts (`aws-create-resources.sh`, `aws-create-route53-record.sh`) bootstrap required networking resources from your workstation; source them to export environment variables into the current shell.
- Configuration assets live in `etc/ssh/` and `etc/issue.net`; copy them to the matching system locations during setup.

## Build, Test, and Development Commands
- `source aws-create-resources.sh` — provisions VPC, security groups, and allocates networking defaults in your active AWS profile.
- `sudo UNATTENDED=true ./initial.sh` — idempotent baseline install; runs `remove.sh` then `install.sh` before rebooting.
- `sudo ./add-client.sh alice@ipad` — generates client config, updates `wg0.conf`, and prints a QR code.

## Coding Style & Naming Conventions
- All scripts use `#!/bin/bash`; keep Bash 4+ compatibility, avoid GNU-only extensions.
- Indent with two spaces inside conditionals/loops; align multi-line commands with backslashes sparingly.
- Use uppercase snake case for environment variables (`WIREGUARD_HOSTNAME`), lowercase with hyphens for script names, and prefer descriptive function names (`read_input`).

## Testing Guidelines
- Run `shellcheck *.sh` locally before committing; fix warnings or document the rationale.
- Validate destructive flows (`remove.sh`, `reset.sh`) on disposable instances only.
- After script changes, run `sudo ./initial.sh` followed by `sudo ./add-client.sh test@device` to ensure provisioning and client enrollment still succeed.

## Commit & Pull Request Guidelines
- Follow the existing history: begin subject lines with an uppercase action tag (`REFACTOR`, `UPDATE`, `FIX`) followed by a concise summary.
- Each PR should describe the scenario tested, note any required AWS environment variables, and attach logs for provisioning scripts when behavior changes.

## Security & Configuration Tips
- Never commit real domain names, private keys, or `clients/*.conf`; use redacted examples.
- Rotate the EC2 metadata token logic if AWS changes IMDS v2 behavior, and document any new required IAM permissions in `README.md`.
