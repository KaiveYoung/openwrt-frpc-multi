# Security Policy

Security fixes currently target the unreleased `0.3.0` development version with `frpc 0.66.0`; there is no released supported version yet. There is no long-term support commitment or response SLA. Other firmware and dependency versions require independent compatibility assessment.

## Private Reporting

Use [Report a vulnerability](https://github.com/KaiveYoung/openwrt-frpc-multi/security/advisories/new) when GitHub private reporting is enabled. If that entry is unavailable, open an [Issue](https://github.com/KaiveYoung/openwrt-frpc-multi/issues/new) requesting a private contact channel without disclosing vulnerability details. Do not post exploits, configurations, or credentials publicly.

Include affected versions, prerequisites, impact, and a minimal reproduction using synthetic data. Coordinate disclosure with maintainers. If credentials have leaked, revoke or rotate them immediately; deleting a file does not remove copies from Git history, logs, or caches.

## Security Boundaries

- The service requires device administration privileges and is not a low-trust multi-tenant isolation system.
- UCI, generated TOML, and backups may contain plaintext secrets. Restrictive file permissions and UI masking do not protect secrets from root or full device access.
- RPC exposes fixed status, apply, and connection actions, not arbitrary commands, file reads, raw TOML, or the frpc management API.
- Configure trusted CAs and hostname validation for TLS. Skipped verification or plaintext OIDC endpoints can expose credentials.
- Status collection uses version-pinned debug logs in private pipes and bounded memory, not shared syslog or browser-accessible raw logs. Sensitive data may still pass through memory.
- Login status is observational, not proof of application reachability. Malicious server log content, detection delays, and high-load backpressure remain limitations.
- Visitors bind to loopback by default. Broader listeners and SOCKS/HTTP proxies require appropriate access controls; proxy authentication does not encrypt the client link.

See [Configuration Reference](docs/configuration.md) for TLS, listener, and authentication settings.
