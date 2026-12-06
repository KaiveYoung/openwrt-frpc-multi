# Project Guidelines

## Scope

- This project provides an OpenWrt frpc multi-connection service and LuCI interface. The project root is the directory containing this file, not the workspace root `/`.
- Use current source code and [architecture](docs/architecture.md) as implementation references. Local development notes are not public documentation or authorization for device operations.
- Make the smallest relevant change, reuse OpenWrt/LuCI tools, and preserve user and other agents' work. Do not perform unauthorized commits, pushes, or destructive Git operations.
- Discussion and planning do not authorize implementation, deployment, or system changes. Respect the current task and tool permissions.

## Language and Documentation

- English is primary; Simplified Chinese is secondary. Use English identifiers, comments, diagnostics, and source UI strings, with Chinese UI text in translation resources.
- Keep literal Chinese characters out of source code and build scripts outside translation resources. Use escaped literals when runtime text requires Chinese.
- Keep `README.md` as the English original and `README.zh-CN.md` as its translation, with language links at the top of both. Keep commands, paths, identifiers, and meaning consistent.
- Keep public documentation concise and reader-facing: installation, configuration, features, compatibility, security, and contribution instructions.
- Do not add development diaries, reasoning transcripts, task reports, personal device details, local paths, or acceptance logs to public documentation. Do not append routine work records to design documents.

## No Tests

- Do not add, restore, or maintain test cases, fixtures, test harnesses, test runners, or test-only CI jobs unless the user explicitly changes this requirement.
- Do not introduce test frameworks or dependencies, or recreate the removed test suites under another name.
- Use existing syntax, translation, and build tools for verification. Perform manual device verification only when explicitly authorized. Report actual checks and limitations without claiming unperformed checks passed.

## Runtime Constraints

- Keep multiple connections running independently, with one upstream frpc process per connection under procd and stable IDs for child references.
- Use UCI as the persistent source and generate per-connection TOML. Transport and proxy type are separate dimensions: TCP uses `tcp`, WS uses `websocket`, and WSS uses `wss`.
- Preserve typed allowlists, TOML escaping, disabled-child filtering, atomic application, changed-instance isolation, and idempotence.
- A running process does not establish successful login or forwarding. Display unknown without trustworthy status evidence. TLS enablement alone does not establish certificate validation.
- Preserve the `frpc 0.66.0` and Lua 5.1 baseline. Confirm relevant target versions before changing compatibility assumptions.

## Safety

- Do not operate devices without authorization. Start authorized operations with normal SSH host verification and a read-only inventory of relevant versions, services, paths, ports, and resources.
- Before deployment, identify ownership, backups, affected paths, and recovery procedures. Obtain separate approval for changes affecting management connectivity.
- Do not flash firmware, reboot, change network/firewall/SSH settings, disable unrelated services, or uninstall dependencies without explicit authorization.
- Use independent service and UCI namespaces; do not overwrite `/etc/init.d/frpc` or `/etc/config/frpc` or silently migrate legacy configuration.
- Restrict secret-bearing files and backups, redact diagnostics, and never expose credentials in browser responses or public files.
- RPC must expose only fixed actions and validated connection IDs, not arbitrary commands, file access, or configuration injection. Any management API must be authenticated and loopback-only.
- Clean up only task-owned files and instances. Review the final change scope and report changed files, actual checks, and remaining limitations.
