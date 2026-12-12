# Frostbyte â€” Rivals suite

Black-and-snow ESP, aim assist and silent aim for **RIVALS** (Roblox), with a built-in in-game menu. Single file, no dependencies besides a normal executor that supports `HttpGet` and `Drawing`.

## Load it

Paste this into your executor and execute:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/soltansergiu/frostbyte-rivals/main/frostbyte_rivals.lua"))()
```

## In-game menu

Press **Right Shift** to open/close. Black glass panel with falling snow, three tabs, pill toggles, and stepper sliders.

- **Visuals** â€” ESP master, boxes, names, distance, health bars, chams, fullbright, watermark.
- **Aim** â€” aim assist, silent aim, silent FOV, team/wall/silent-wall checks, FOV ring, aim key, hold/toggle, aim FOV, smoothing, velocity lead.
- **More** â€” ESP range, live hook/target/bridge status, reset defaults.

Mouse: click rows, `-` / `+` on sliders, drag the title bar. Keyboard: `Up` / `Down` select, `Left` / `Right` adjust, `Enter` toggle, `Esc` close.

## Aim

- **Aim assist** rotates the camera toward the closest visible head inside the FOV ring. Runs after the game's camera update (`BindToRenderStep` camera priority + 1) so game camera scripts can't overwrite it.
- **Silent aim** doesn't move your view at all â€” it redirects the client-side hit calculation (mouse `Hit` / `Target` / `UnitRay` reads and player-fired `Raycast` / `FindPartOnRay` calls) toward the target while the key is held. Needs executor metamethod hooks.
- The watermark status line reports `aim / silent / hooks / target` live, so you can see whether a hook is active and whether a target is locked.

## Notes

- If the More tab says `Silent hooks: blocked`, your executor won't allow `hookmetamethod` / `getrawmetatable` â€” camera aim assist still works.
- Silent aim suits hitscan weapons. Projectile weapons still need velocity lead (`Velocity lead` row on the Aim tab).
- The suite also pairs with the **Frostbyte desktop app** (`http://127.0.0.1:7823/config`). Menu changes override the app until the script reloads.
- Version 1.4.0
