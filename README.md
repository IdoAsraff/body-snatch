# Body Snatch — 3-player monster prototype

Greybox prototype to test one idea: **your friend's voice is real, but their body is now the monster.**
Godot 4.8, GDScript, primitive shapes only. Voice runs over Discord: everyone joins one call, and the monster mutes their mic.

## Running it

**Windows (friends):**
1. Install [Git for Windows](https://git-scm.com/download/win) once, then clone the repo (or `git pull` to update).
2. Double-click **`play.bat`**. The first run downloads Godot 4.8 (~70 MB) into `tools\godot`. After that it starts straight away.

**macOS (host):** Godot 4.8 must be in `/Applications`. Double-click **`play.command`**. If macOS blocks it, right-click it and choose Open once.

There's no export step: the scripts run the project with the Godot engine directly, and every computer runs the same code from git.

**Debug mode (test alone):** `debug.command` on Mac, `debug.bat` on Windows. It opens 3 small windows: a host and 2 clients. The round starts by itself. Click a window to control it.
- `LAG=75 ./debug.command` simulates a 150 ms ping (75 ms each way). On Windows: `debug.bat --lag=75`.
- `MONSTER=1 ./debug.command` chooses which window starts as the monster (0, 1 or 2).
- Debug keys, only in debug mode: **F5** force a catch, **F6** skip the kill recharge, **F7** lights on (your screen only).

## Connecting

The host clicks **Host game**. The others type the host's address and click **Join game**. The host clicks **Start round** once 3 players are in. The join screen remembers the last address. You can type `100.64.1.2:7777` or put the port in its own box.

### Option A: Tailscale (recommended, no router setup)
1. Everyone installs **Tailscale** from https://tailscale.com/download and signs in.
2. The host invites the others to their tailnet: Tailscale admin console → *Users* → *Invite users*. Or share the host machine with them: *Machines* → `...` → *Share*.
3. The host opens the Tailscale app and copies their address. It starts with `100.`. The game also shows it after you click Host.
4. Friends paste that address into **Join address**, keep port `7777`, and click **Join game**.

### Option B: Port forwarding
1. On the host's router, forward **UDP port 7777** to the host computer's local IP. The game shows it after you click Host, usually `192.168.x.x`.
2. Allow Godot through the host's firewall when asked. On macOS: System Settings → Network → Firewall.
3. The host finds their public IP (search "what is my ip"). Friends join with that address and port 7777.

If anyone disconnects, the round ends and everyone returns to the lobby. Scores are kept.

## Controls

| Key | Survivor / impostor | Monster (stage 1) |
|---|---|---|
| WASD, mouse | Move, look | Move, look (third person) |
| Left click | Shoot | Catch |
| Right click | Flashlight on/off | Morph into the object you aim at / back to true form |
| E | Use station (hold at levers) | Eat (hold, in the pantry) |
| G | Hand over flashlight, else gadget | — |
| Q | Use gadget | — |
| F | Kill (impostor, when ready) | — |
| Esc | Free the mouse / leave a station | |
| F1 | Tuning panel (host only) | |

Stations: **keypad** (kitchen) takes the 4 symbols shown on the **screen** (storage room). Use keys 1–8 or click. The symbols are `+ # @ % & $ = ?`, read aloud as plus, hash, at, percent, and, dollar, equals, question. **Levers**: one per room, both held with E at the same time. **Generator** (back hall): click or press Space when the needle is in the green. Leave any station with WASD, E or Esc.

## Tuning (F1, host only)

Every gameplay number and on/off switch is listed in `scripts/config.gd` with its default, range and description. The panel builds itself from that list, so a new entry there appears in the panel automatically. Changes sync to all players straight away. Entries marked "(next round)" apply when the next round starts.

**Presets:** type a name and click Save. Presets are JSON files in `presets/`, next to the game. "Default" is always available and can't be overwritten.

## Project layout

- `scripts/config.gd`: all tunable values (autoload `Config`)
- `scripts/net.gd`: ENet host/join; all traffic as named messages; simulated lag
- `scripts/server.gd`: host authority (rules, timers, scoring, secrets)
- `scripts/game.gd`: client side of a round (world, input, vision, stations)
- `scripts/body.gd`: one character script for survivors, the monster and the stolen body
- `scripts/map.gd`, `scripts/props.gd`: level, furniture, stations, object spots and meshes
- `scripts/hud.gd`, `scripts/tuning_panel.gd`, `scripts/main.gd`, `scripts/sfx.gd`: UI, lobby and generated sounds
- `tests/autotest.sh [lag_ms]`: runs 3 headless instances and plays one scripted round per scoring-table row. This checks the rules, not balance. `tests/run.sh tests/test_map.tscn` checks the object-layout rules.

## How the catch works (important for testing)

The victim's character node is never replaced. The host gives control of that body to the monster's player. The monster's client starts driving it, and the victim's client keeps the same camera but loses control. The other survivor's client receives exactly one message: the monster's own body disappears. That's only visible if they were looking at it. Their HUD, sounds and messages don't change, and nothing is printed to the console. Secret data (stage, recharge, fake readings, the impostor's fake battery) is sent only to the monster's and victim's computers.

## Assumptions (things the brief left open)

- No `.exe` export: `play.bat` and `play.command` run the project with Godot. Debug keys only work when launched with `--debug`, which the debug scripts do and the play scripts don't. A real exported build disables them too.
- Returning from a disguise to true form also takes the morph time and pops. The monster can't move while morphing.
- A disguise turns towards the camera direction only while it slides. Standing still, the camera looks around freely.
- The "seen" icon shows when either survivor has the monster in view with no wall or furniture in between, labelled with that survivor's colour (`SEEN by BLUE`).
- Line of sight for catches and kills counts walls only. Objects and furniture don't block a catch.
- The host accepts catches, kills and handovers within range + `lag_tolerance` (1 m). Shots are judged by what the shooter saw; the host checks only the range.
- Handing over the flashlight keeps its on/off state. A flashlight handed over by the impostor takes on its fake battery reading.
- Impostor gadget: the beep plays immediately. Then the impostor presses 1/2/3 to pick the reading their (and the victim's) screen shows. The beep is heard by everyone within 10 m.
- If the victim was holding a lever at the moment of the catch, the impostor immediately gets a "grip slipping" prompt.
- Station progress (lever bar, generator hits, locks, DONE) is shown on the station itself, not in the HUD. This keeps the HUD to what the brief lists. Generator hits are shared and stay if you step away.
- No interaction prompts. Survivors have no footstep sounds (the brief only gives monster footsteps). Gunshots have no visual tracer.
- The flashlight click is heard within 6 m. The battery recharges at full ÷ `battery_recharge_time` while off, even when not full.
- Roles rotate in join order. Which survivor starts with the flashlight is random; the other gets the gadget.
- Object spots: 32 per room are generated once from a fixed seed, with a walkability check (1.2 m paths, no sealed pockets). Each round the host picks the objects so that every point in a room is within ~2.2 m of an object or furniture, every type appears at least twice per room, and each station has at least 3 objects within 4 m. Hall and pantry spots are hand-placed.

## Known issues / not yet verified

- **Only tested on one Mac**: the 3-instance automated rules test (every scoring row passes at 0 and 150 ms simulated ping), a short 3-window debug launch, and screenshots. Nobody has played it with a mouse yet. Not yet run on Windows or across real networks.
- The host plays at zero latency, which is a slight advantage.
- Remote players are shown about 0.12 s in the past for smoothing (`interp_delay`).
- At the moment of a catch, the stolen body may jump a few centimetres on the other survivor's screen when control changes hands.
- Flashlight toggling waits for the host, so at high ping it reacts a little late.
- The default `lag_tolerance` (1 m) is generous: a catch can land from about 2.5 m. Tune it down if it feels unfair.
- Darkness, light brightness and object recognition distance were only checked with screenshots, on a Mac. Monitors differ, so `dark_ambient`, `glow_energy` and `fl_energy` probably need tuning.
