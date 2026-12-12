# Frostbyte — Rivals suite

Winter-blue ESP, aim assist and silent aim for **RIVALS** (Roblox), with a built-in in-game menu. Single file, no dependencies besides a normal executor that supports `HttpGet` and `Drawing`.

## Load it

Paste this into your executor and execute:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/soltansergiu/frostbyte-rivals/main/frostbyte_rivals.lua"))()
```

## In-game menu

Press **Right Shift** to open/close the menu.

- Click rows to toggle them, use `-` / `+` for sliders.
- Keyboard: `Up` / `Down` select, `Left` / `Right` adjust, `Enter` toggle.
- Drag the title bar to move the panel.

## Features

**Visuals**
- ESP boxes, names, distance, health bars (Drawing API)
- Chams via `Highlight` (works without Drawing)
- Fullbright, watermark

**Aim**
- Smooth camera aim assist with FOV ring
- **Silent aim** — your shots go to the target inside the silent FOV without moving the camera. Works by hooking mouse `Hit` / `Target` / `UnitRay` and player-fired `Raycast` calls (`hookmetamethod` / `getrawmetatable`).
- Team check, wall check (separate toggle for silent aim), velocity lead
- Aim key: RMB / LMB / E / Q / Shift / Caps, hold or toggle

## Notes

- Silent aim needs executor metamethod hooks. If your executor blocks `hookmetamethod`, the toggle shows READY=no in the menu footer and only the camera aim assist works.
- The suite also pairs with the **Frostbyte desktop app** (`http://127.0.0.1:7823/config`) for live tuning from Windows. The in-game menu works standalone; anything you change in the menu overrides the app until the script reloads.
- RIVALS updates can change raycast paths. If silent aim stops landing, the fallback is camera aim assist plus the FOV ring.
- Version 1.1.0
