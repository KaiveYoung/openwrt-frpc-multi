# Contributing

Bug reports, focused fixes, and documentation improvements are welcome. Follow the [Code of Conduct](CODE_OF_CONDUCT.md). Report vulnerabilities privately under the [Security Policy](SECURITY.md).

## Issues and Pull Requests

Use the repository's [Issues](https://github.com/KaiveYoung/openwrt-frpc-multi/issues) for non-security reports and proposals. Fork [the repository](https://github.com/KaiveYoung/openwrt-frpc-multi), make a focused change on a branch, and open a [Pull Request](https://github.com/KaiveYoung/openwrt-frpc-multi/pulls). See [Installation and Build](docs/installation.md) for source build commands.

- Read the [README](README.md), [configuration reference](docs/configuration.md), and [architecture](docs/architecture.md). Discuss major features or compatibility changes in an Issue first.
- Include package, OpenWrt, architecture, frpc, and LuCI versions, minimal reproduction steps, expected behavior, and sanitized diagnostics. Distinguish process state, login state, and working application traffic.
- Never include credentials, real configurations, private keys, backups, or personal deployment details. Use synthetic examples.
- Keep changes focused. Explain user impact, compatibility, security implications, rollback, and which checks were performed or remain unverified.

## Code Conventions

- Use English for identifiers, comments, source UI strings, and documentation. Keep Chinese UI text in translation resources; maintain README translation parity.
- Keep Lua 5.1 compatibility, POSIX shell, and native LuCI forms/UCI/RPC. Follow existing formatting and avoid new frameworks or frpc forks.
- Preserve stable connection IDs, typed allowlists, deterministic TOML, secret protection, and restricted RPC/ACLs.
- Update affected user documentation and the changelog when behavior changes. Follow `AGENTS.md` for automated contributions.
- Device operations require explicit authorization, verified SSH identity, backups, and rollback. Preserve existing services and configuration; do not alter network or management access without separate approval.

## Verification

Use existing syntax, translation, and build tools relevant to the change. Do not add test cases, fixtures, test harnesses, test runners, or test-only CI jobs under the current project policy. State exactly which checks ran and their results; do not claim device compatibility from a successful package build or perform device operations without authorization.

## Releases

Version `0.3.0` is in development and not yet released. Keep its changes under `Unreleased` until publication. Published packages, if available, belong in [Releases](https://github.com/KaiveYoung/openwrt-frpc-multi/releases); otherwise users must build from source.

Maintainers use stable tags in the form `vX.Y.Z`, matching `PKG_VERSION` in both package Makefiles. Their `PKG_RELEASE` values must also match. Before tagging, move the version's changes to a dated `## X.Y.Z - YYYY-MM-DD` changelog entry and update installation examples when versions change. The workflow rejects tags without a matching dated entry.

The release workflow builds IPK and APK assets for the backend, LuCI interface, and Chinese language package, then publishes them with `SHA256SUMS`. Assets are unsigned. Checksums detect corruption but do not authenticate the publisher. Review build results and compatibility limitations before release; a successful build does not establish device runtime compatibility. See [Installation and Build](docs/installation.md).

## License

Submit only work you have the right to contribute under the [MIT License](LICENSE). Retain third-party copyright and license notices.
