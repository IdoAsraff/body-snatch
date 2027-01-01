# Body Snatch — 3-player monster prototype

Greybox prototype to test one idea: **your friend's voice is real, but their body is now the monster.**
Godot 4.8, GDScript, primitive shapes only. Voice runs over Discord: everyone joins one call, and the monster mutes their mic.

**The round:** one big dark room. The two survivors stand on a small island in the middle, where all the task stations are. One of them works the stations; the one holding the flashlight can't work and keeps watch instead. The monster starts in a corner and creeps in through clutter, walls and crate stacks, disguised as objects. It's a game of red light, green light: the monster moves while nobody is looking, and the survivors try to spot (and shoot) the object that wasn't there before. If the monster catches a survivor, it takes over their body and has to pass as them. Its tells: its gun only clicks, its flashlight battery reading is wrong, and it sees the stations through a swirl.

## Running it

**Easiest:** download the game from [Releases](https://github.com/IdoAsraff/body-snatch/releases/latest), unzip and open it. Nothing else to install.
- Windows: if SmartScreen appears, click *More info* > *Run anyway*.
- macOS: the app is not signed by Apple. Try to open it once, then allow it in System Settings > Privacy & Security > *Open Anyway*.

Or run it from the code:

**Windows (friends):**
1. Install [Git for Windows](https://git-scm.com/download/win) once, then clone the repo (or `git pull` to update).
2. Double-click **`play.bat`**. The first run downloads Godot 4.8 (~70 MB) into `tools\godot`. After that it starts straight away.

**macOS (host):** Godot 4.8 must be in `/Applications`. Double-click **`play.command`**. If macOS blocks it, right-click it and choose Open once.

The scripts run the project with the Godot engine directly, and every computer runs the same code from git.

**Debug mode (test alone):** `debug.command` on Mac, `debug.bat` on Windows. It opens 3 small windows: a host and 2 clients. The round starts by itself. Click a window to control it.
- `LAG=75 ./debug.command` simulates a 150 ms ping (75 ms each way). On Windows: `debug.bat --lag=75`.
- `MONSTER=1 ./debug.command` chooses which window starts as the monster (0, 1 or 2).
- Debug keys, only in debug mode: **F5** force a catch, **F6** skip the kill recharge, **F7** lights on (your screen only).

## Playing together

1. One player clicks **Host a game**.
2. Everyone else sees it under **Open games** and clicks **Join**.
3. With 3 players in, the host clicks **Start round**.

It is the same on one Wi-Fi and over the internet, on Windows and macOS together. No accounts, addresses or router setup. If Windows or macOS asks whether the game may use the network, allow it. Everyone needs the same version of the game.

**Everyone who runs this game sees every open game.** To have a list of your own, start the game with `-- --room=some-secret-word` on every computer.

How it connects, tried in this order:
1. **Same network**: the host announces the game on the local network. Works without internet.
2. **Internet, direct**: both computers ask a public STUN server for their address and open their routers for each other.
3. **Internet, relay**: if the routers do not allow that, messages go encrypted through free public MQTT brokers (HiveMQ, with EMQX as backup). About 0.2 s round trip, and short hiccups are possible. The lobby shows which way was used. If it says relay and feels slow, let somebody else host.

The open-games list also uses those brokers. They are free test services without any guarantee; if both are down, the same network and **Join by address** still work. The names in the list are scrambled with a key that is in this repo, so do not treat them as secret. As in most direct multiplayer games, players who join each other can learn each other's IP address.

**Join by address** is the old way: type the host's address (Tailscale, or a router with UDP port 7777 forwarded).

If anyone disconnects, the round ends and everyone returns to the lobby. Scores are kept.

## Controls

Press **I** in a round to see your own controls, which depend on your role.

| Key | Survivor / impostor | Monster (stage 1) |
|---|---|---|
| WASD, mouse | Move, look | Move, look (third person) |
| Left click | Shoot (empty gun: a dry click) | Catch (when the ring turns red) |
| Right click | Flashlight on/off | Become the object you aim at / back to true form |
| 1–8, 0 | — | Become the nearest object of that type (list on the left) / true form |
| E | Use station (hold at the lever). Not while holding the flashlight | Eat (hold, in the pantry; only with hunger on) |
| G | Hand over flashlight, else gadget | — |
| Q | Use gadget | — |
| F | Kill (impostor, when ready) | — |
| I | Controls | Controls |
| Esc | Free the mouse / leave a station | |
| F1 | Tuning panel (host only) | |

Stations, all on the centre island within reach of one spot: **keypad** takes the 4 symbols shown on the **screen** right next to it (keys 1–8 or click). The symbols are `+ # @ % & $ = ?`. **Lever**: hold E. **Generator**: click or press Space when the needle is in the green. Leave any station with WASD, E or Esc. Whoever holds the flashlight can't use stations (switch `sw_light_no_tasks`). Hand it over with G to swap jobs.

The monster sees how far the nearest survivor is under its crosshair. When one is in catch range (and no wall is in between), the ring on the floor, the crosshair and that survivor's outline turn red and it says `IN RANGE - CLICK TO CATCH`.

## Tuning (F1, host only)

Every gameplay number and on/off switch is listed in `scripts/config.gd` with its default, range and description. The panel builds itself from that list, so a new entry there appears in the panel automatically. Changes sync to all players straight away. Entries marked "(next round)" apply when the next round starts.

**Presets:** type a name and click Save. Presets are JSON files in `presets/`, next to the game. "Default" is always available and can't be overwritten.

## Project layout

- `scripts/config.gd`: all tunable values (autoload `Config`)
- `scripts/net.gd`: host/join in all three ways; all traffic as named messages; simulated lag
- `scripts/finder.gd`: the list of open games (local network + internet)
- `scripts/relay_link.gd`, `scripts/mqtt.gd`, `scripts/seal.gd`, `scripts/stun.gd`: relay connection, broker client, encryption, public address lookup
- `export_presets.cfg`: Windows and macOS builds (Project > Export). The Mac app is not signed by Apple, so a downloaded copy must be allowed once in System Settings > Privacy & Security
- `scripts/server.gd`: host authority (rules, timers, scoring, secrets)
- `scripts/game.gd`: client side of a round (world, input, vision, stations)
- `scripts/body.gd`: one character script for survivors, the monster and the stolen body
- `scripts/map.gd`, `scripts/props.gd`: the room, terrain, furniture, stations, object spots and meshes
- `scripts/hud.gd`, `scripts/tuning_panel.gd`, `scripts/main.gd`, `scripts/sfx.gd`: UI, lobby and generated sounds
- `tests/online.sh [way ...]`: the same scripted rounds over every way of connecting, in parallel
- `tests/autotest.sh [lag_ms]`: runs 3 headless instances and plays one scripted round per scoring-table row. This checks the rules, not balance. `tests/run.sh tests/test_map.tscn` checks the object-layout rules. Screenshots (needs a window): `Godot --path . -- --debug --autotest=preview:VIEW --shot=out.png` with VIEW `top`, `monster`, `impostor`, `disguise`, `flash` or `lit`; add `--help=1` to show the controls panel.

## How the catch works (important for testing)

The victim's character node is never replaced. The host gives control of that body to the monster's player. The monster's client starts driving it, and the victim's client keeps the same camera but loses control. The other survivor's client receives exactly one message: the monster's own body disappears. That's only visible if they were looking at it. Their HUD, sounds and messages don't change, and nothing is printed to the console. Secret data (stage, recharge, fake readings, the impostor's battery reading) is sent only to the monster's and victim's computers.

## Assumptions (things the brief left open)

- `play.bat` and `play.command` run the project with Godot; builds are optional. Debug keys only work when launched with `--debug`, which the debug scripts do and the play scripts don't. A real exported build disables them too.
- Returning from a disguise to true form also takes the morph time and pops. The monster can't move while morphing.
- A disguise turns towards the camera direction only while it slides. Standing still, the camera looks around freely.
- The "seen" icon shows when either survivor has the monster in view with no wall or furniture in between, labelled with that survivor's colour (`SEEN by BLUE`).
- Line of sight for catches and kills counts walls only. Objects and furniture don't block a catch.
- The host accepts catches, kills and handovers within range + `lag_tolerance` (1 m). Shots are judged by what the shooter saw; the host checks only the range.
- Handing over the flashlight keeps its on/off state. There is one real battery. Both survivors see its level in the HUD, but the impostor's HUD (and the victim's) shows it off by 25–45 % (`imp_battery_off_min/max`), so asking "what's the battery at?" can catch it out.
- The impostor's gun is empty (`sw_imp_empty_gun`): its HUD says 0 bullets and firing only makes a dry click, heard within 8 m. Any survivor out of bullets clicks the same way.
- The impostor (and the victim watching) see everything through a swirl while within 2.8 m of the island centre or at a station (`imp_swirl`, 0 = off). The old penalties still apply: slow keypad, slipping lever grip, faster generator needle.
- Impostor gadget: the beep plays immediately. Then the impostor presses 1/2/3 to pick the reading their (and the victim's) screen shows. The beep is heard by everyone within 10 m.
- If the victim was holding the lever at the moment of the catch, the impostor immediately gets a "grip slipping" prompt.
- Station progress (lever bar, generator hits, locks, DONE) is shown on the station itself, not in the HUD. Generator hits stay if you step away.
- Hunger is off by default (`sw_hunger`). With it on, the monster eats in the pantry, a closet in the south-east corner where it also starts.
- No interaction prompts. Survivors have no footstep sounds (the brief only gives monster footsteps). Gunshots have no visual tracer.
- The flashlight click is heard within 6 m. The battery recharges at full ÷ `battery_recharge_time` while off, even when not full.
- Roles rotate in join order. Which survivor starts with the flashlight is random; the other gets the gadget.
- Object spots: 160 are generated once from a fixed seed in the ring between the island (3.6 m clear radius) and the walls, with a walkability check (1.2 m paths, no sealed pockets). Each round the host picks `objects` (110) of them so that every point in the ring is within ~2.2 m of an object, wall or furniture, and every type appears at least `min_per_type` times. Walls, pillars, furniture and crate stacks are hand-placed in `map.gd`.

## Known issues / not yet verified

- **Online play is only tested on one Windows PC**: every way of connecting passes the scripted rounds there, also with the relay's fast service stopping on purpose. Not yet tried between two homes or on a Mac.
- **The original prototype was only tested on one Mac**: the 3-instance automated rules test (every scoring row passes at 0 and 150 ms simulated ping), a short 3-window debug launch, and screenshots. Nobody has played it with a mouse yet.
- The host plays at zero latency, which is a slight advantage.
- Remote players are shown about 0.12 s in the past for smoothing (`interp_delay`).
- At the moment of a catch, the stolen body may jump a few centimetres on the other survivor's screen when control changes hands.
- Flashlight toggling waits for the host, so at high ping it reacts a little late.
- The default `lag_tolerance` (1 m) is generous: a catch can land from about 2.5 m. Tune it down if it feels unfair.
- Darkness, light brightness and object recognition distance were only checked with screenshots, on a Mac. Monitors differ, so `dark_ambient`, `glow_energy` and `fl_energy` probably need tuning.
