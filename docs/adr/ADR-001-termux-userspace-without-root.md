# ADR-001: Termux Userspace Without Root (and On-Demand `proot-distro`)

- **Status:** Accepted
- **Date:** 2026-12-28

## Context

Repurposing an Android phone into a 24/7 Linux server can be done either by unlocking the bootloader and flashing a custom ROM/kernel/root, or by running an unrooted stock Android OS with Termux native userspace.

## Decision

Standardize on **unrooted stock Android + Termux native userspace** for all 24/7 daemons, with **`proot-distro` (Debian) strictly on-demand**.

## Rationale

- **Preserves Vendor Charge Limits & Thermal Drivers:** Stock firmware retains native 80–85% battery protection and tested thermal throttling.
- **Safe for Broken-Touchscreen Devices:** Bootloader unlocks and custom recoveries (TWRP) frequently lack reliable USB mouse support and carry bricking risk.
- **Zero-Idle Policy for `proot-distro`:** Keeping Debian installed uses ~400 MB of disk and **0% CPU/RAM** when idle, while running 24/7 services natively in Termux avoids `ptrace` syscall overhead (~10–30%) and unnecessary heat.

## Consequences

- **Positive:** Broad compatibility across Samsung, Pixel, Xiaomi, Motorola, OnePlus, and tablets; fast, reversible setup; minimal thermal load.
- **Trade-offs:** No native Docker Engine (`cgroups`/overlayfs require root) and services bind to unprivileged ports (`> 1024`). Native Termux packages cover our full homelab stack cleanly.
