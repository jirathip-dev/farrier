---
name: farrier
description: Install a daemon as a launchd or systemd job with the farrier-service crate. Use when a Rust daemon or CLI installs, restarts or removes its own job.
---

# farrier

One library crate, `farrier-service`, from crates.io: `farrier-service = "0.1"`.

| you need to | use |
|---|---|
| write, load, restart or remove a per-user launchd or systemd job | `farrier-service` |

## Pages

- [farrier-service's README](../../crates/farrier-service/README.md), also its crates.io page: each `Job` field, the plist and unit keys it writes, and the verbs.

## Rules for callers

- Use the crate's public items only; never start `launchctl` or `systemctl` yourself for a job.
- The crate prints, logs and alerts nothing: it returns an outcome, and your daemon says what it means.
