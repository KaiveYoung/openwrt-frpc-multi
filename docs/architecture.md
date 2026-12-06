# Architecture

FRP Multi-Connection manages upstream `frpc 0.66.0` through OpenWrt procd and a native LuCI interface. Each connection has its own process and TOML file; multiple connections run concurrently with independent proxies and visitors. There is no automatic failover between connections.

## Data Flow

```text
LuCI forms -> UCI drafts -> commit frpc-multi -> restricted RPC
                                                         |
init / local CLI -> flock -> manager <--------------------+
                              | committed UCI
                              | validation -> TOML -> frpc verify
                              | atomic file replacement
                              v
                            procd
                              | frpc-multi/<connection ID> -> frps
                              | frpc-multi-observer/<connection ID>
                              v
status <- process identity + effective TOML + login observations
```

The frontend uses LuCI forms, UCI, RPC, and polling without an additional framework. The backend validates typed field allowlists, generates deterministic TOML, and targets individual procd instances rather than replacing the entire service.

## Configuration and Files

| Path | Purpose |
| --- | --- |
| `/etc/config/frpc-multi` | Sole editable persistent configuration; mode 0600 |
| `/var/lock/frpc-multi.lock` | Serializes CLI, RPC, init, and status operations |
| `/var/etc/frpc-multi/<id>.toml` | Effective runtime TOML; mode 0600 |
| `/var/etc/frpc-multi/.candidate/` | Temporary validated candidates |
| `/var/etc/frpc-multi/.state` | Apply errors, rollback, and temporary stop records |
| `/var/etc/frpc-multi/.observe/` | Private FIFO channels and fixed-schema connection observations |
| `/etc/frpc-multi/certs/` | User-supplied certificates and private keys |

Runtime directories are root-owned with mode 0700; state, observation, and FIFO files use mode 0600. Runtime files are generated from committed UCI, not LuCI drafts, and are not a second editable configuration source. The service does not migrate or overwrite `/etc/config/frpc`.

## Apply and Lifecycle

Apply validates all sections, including disabled ones, then generates and natively verifies candidates for every enabled connection. It checks for concurrent persistent configuration changes before switching instances. Unknown fields and invalid references are rejected; strings and map keys are safely TOML-encoded.

Changed files are published atomically. Only changed, stopped, or errored instances are updated; identical effective configuration leaves running instances untouched. A label-only change does not restart a connection. Local startup failure triggers an attempt to restore that connection's previous file and process.

Apply is not an all-connections transaction: one failure does not undo successful updates elsewhere. Runtime rollback does not revert committed UCI. Authentication failures are handled by frpc reconnection, not local configuration rollback.

Init `start`, `reload`, and `restart` all perform idempotent apply. Use `frpc-multi action <id> restart` to force one instance to restart. Temporary stop does not change UCI; a later apply may start an enabled connection again.

## Status and Interfaces

Process existence, login state, and apply synchronization are separate. Observers interpret the pinned version's console events and bind observations to the current boot, client, and observer process identities. Missing, stale, or mismatched evidence yields `unknown`, not `online`.

`online` means a successful control-connection login was observed for the current attempt. It does not prove proxy registration, forwarding, certificate identity, or configuration synchronization. See [status meanings](configuration.md#status-meanings) for connection and apply states.

The local CLI provides `status`, `apply`, `action <id> start|stop|restart`, and `stop-all`. The `frpc-multi` RPC object exposes only `status`, `apply`, and validated single-connection actions. CLI responses are JSON; `frpc-multi-check` is a separate validation-only command. Status reports fixed error codes rather than secrets, generated TOML, or raw logs.

The checker explicitly requires `frpc 0.66.0`; the service manager performs strict native configuration verification but does not repeat the version comparison. Keep the installed binary pinned, including when upgrading dependencies.

## Security Boundaries

RPC uses fixed executables and arguments, validated IDs, and package-scoped ACLs. The backend runs with root privileges; it is not a sandbox against local root. Authorized LuCI configuration users can read stored secrets even though status responses omit them.

UCI, TOML, private keys, and backups may contain plaintext credentials. Password masking is not encryption. Raw client logs are drained through private pipes and bounded memory, not persisted or exposed through RPC; this limits available diagnostics.

TLS encryption alone does not guarantee server identity verification or protect external clients accessing public proxy ports. Configure a trusted CA and appropriate server name. The service does not open firewall ports, enable a management API, or modify other FRP services.

See the [configuration reference](configuration.md) for field support and the [installation guide](installation.md) for dependencies and package setup.
