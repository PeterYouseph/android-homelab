# ADR-002: Battery Protection & Thermal Watchdog Strategy

- **Status:** Accepted
- **Date:** 2026-12-28

## Context

Keeping lithium-ion batteries continuously held at 100% SoC and elevated temperature accelerates electrolyte degradation and battery swelling. AMOLED displays also suffer burn-in if left on continuously.

## Decision

Enforce a four-layer hardware and software protection policy:
1. **80–85% Charge Cap:** Use native vendor battery protection (or an external Wi-Fi smart plug cycling 30%–80%).
2. **Low-Heat Power Input:** Disable Fast Charging and use a standard **5V / 1A–2A** wall charger with open ventilation (no thick cases).
3. **10-Minute Thermal & SoC Watchdog:** `scripts/termux/battery-watchdog.sh` queries `Termux:API` (`termux-battery-status`), logs rotated CSV history, updates SSH MOTD, and dispatches rate-limited `ntfy.sh` / Telegram alerts at `>= 40 °C` or `< 20%`.
4. **Screen-Off Operation:** Short Android screen timeout (15–30s) and `scrcpy --turn-screen-off`.

## Consequences

- **Positive:** Protects battery health and provides a built-in UPS against short power outages with early thermal warning.
- **Trade-offs:** Still requires periodic (bi-monthly) physical inspection of the device chassis.
