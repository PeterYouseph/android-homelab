# Vendor Battery Cap & Background Survival Guide

Different Android manufacturers hide charge-limiting and background-app exemptions in different menus. Use the table below to keep your battery safe 24/7 and prevent the OS from killing Termux or Tailscale.

> [!CAUTION]
> **Universal Battery Safety Rule:** Regardless of brand, disable Fast/Super-Fast Charging, use a simple **5V / 1A–2A charger**, keep the phone out of thick cases, keep the screen OFF, and visually inspect the chassis every 1–2 months for any sign of swelling.

---

## Vendor Configuration Matrix

| Vendor / OS | Built-in Charge Cap (80–85%) | Fast Charging Toggle | Background / Doze Survival |
| :--- | :--- | :--- | :--- |
| **Samsung (One UI 4–7)** | *Battery → More battery settings → **Protect battery (85%)*** (One UI 4–6) or *Battery protection → **Maximum (80%)*** (One UI 6.1+) | *Battery → More battery settings → Fast / Super fast charging → **OFF*** | Set *Apps → Battery → **Unrestricted*** for Termux, Termux:Boot, Termux:API, Tailscale. Disable *Put unused apps to sleep*. *(Note: Unrestricted apps are automatically hidden from "Never sleeping apps" — this is normal.)* |
| **Google Pixel (Android 12–15)** | *Battery → Charging optimization → **Limit to 80%*** (Android 15 QPR1+) or use a smart plug (30–80%) on older Pixels | Use a slow 5V/1A–2A USB-A charger (bypasses USB-PD fast charging) | *Apps → App battery usage → **Unrestricted*** for Termux, Termux:Boot, Termux:API, Tailscale. |
| **Xiaomi / Redmi / POCO (MIUI / HyperOS)** | *Battery → Battery protection → **80% limit*** (newer HyperOS) or smart plug on older MIUI | Use a 5V/1A–2A charger (disables Turbo Charge) | Enable **Autostart** AND set *Battery saver → **No restrictions*** for Termux, Termux:Boot, Termux:API, Tailscale; lock Termux in Recents if needed. |
| **Motorola (MyUX / Hello UI)** | *Battery → **Overcharge protection (80%)*** | Use a slow 5V/1A–2A charger | *Apps → Battery → **Unrestricted***; disable *Adaptive Battery* if background daemons stall. |
| **OnePlus / OPPO / Realme (OxygenOS / ColorOS)** | *Battery → Battery health → **Stop charging at 80%*** | Use a standard 5V/1A–2A charger (bypasses VOOC/SuperVOOC) | *App info → Battery usage → Allow foreground + Allow background activity + Allow auto-launch*. |
| **Sony Xperia / ASUS Zenfone** | **Battery Care (80% limit)** / **Steady Charging** | Disable Fast Charging / use 5V charger | Set *Battery → **Unrestricted*** for Termux + Tailscale packages. |

---

## Universal Fallback: Smart-Plug Charge Cycling (Works on ANY Phone)

If your Android model has **no built-in 80–85% charge cap**:

1. Plug the 5V charger into an inexpensive Wi-Fi smart plug (Tapo, Shelly, Tasmota, Sonoff, or Home Assistant-compatible plug).
2. Configure a webhook or Home Assistant automation driven by `battery-watchdog.sh` (or `GET http://<node-ip>:8000/api/status` → `.battery.percentage`):
   - **Turn plug OFF** when battery `>= 80%` (or temperature `>= 39 °C`).
   - **Turn plug ON** when battery `<= 30%`.

This keeps the lithium-ion cell permanently inside the healthiest **30%–80%** voltage window on any device from any manufacturer.
