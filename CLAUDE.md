# Body Snatch

3-player online greybox prototype (Godot 4.8, GDScript, primitive meshes only). Voice chat runs over Discord, outside the game.

## The game
- 2 survivors stand on a small island in the middle of one big dark room. Every task station (keypad + code screen, lever, generator) is within reach of one spot, so they never split up.
- Tasks are deliberately asymmetric: whoever holds the flashlight can't use stations and keeps watch. The other one does the work. They can swap with G.
- The monster (3rd player, third person) starts in a corner and creeps in through clutter and terrain, disguised as copyable objects. It plays like red light, green light. Survivors shoot what looks wrong. Catching a survivor (stage 2) gives the monster that survivor's body.
- Stage 2 is the core idea. The impostor must pass as the friend whose voice has gone quiet. Its tells are deliberate: empty gun (dry click), wrong flashlight battery reading, swirly view and penalties at stations. New tells should be things the real survivor can check by talking.
- Goal right now: test whether the basic loop is fun. Prefer simple and tunable over content.

## How the code works
- `scripts/config.gd`: every gameplay number and switch lives in `DEFS`. The F1 tuning panel builds itself from that list. Add new tunables there and read them with `Config.f/i/b`, never hard-coded.
- `scripts/server.gd`: runs only on the host and is the authority for all rules. Clients send requests (`Net.to_server`), the host validates them and broadcasts results. Secrets (stage, who controls which body, the impostor's readings) go only to the monster's and the victim's peers. Never leak them to the other survivor, not even through console prints.
- `scripts/game.gd`: client side of a round (input, vision, HUD updates, station UIs, the controls text shown with I). `scripts/hud.gd`: UI nodes. `scripts/body.gd`: one character script for everyone. A takeover never replaces the node; control moves to another peer.
- `scripts/map.gd`: the room layout as constants (walls, pillars, furniture, stations, spawns) plus generated object spots. `scripts/props.gd`: meshes and collision layers.
- Message payloads are positional arrays (`pub`, `hud` rows). If you change one, update both the sender in server.gd and the reader in game.gd (the index comments there list the fields).
- Networking (`net.gd`, `finder.gd`, relay/mqtt/stun/seal) is separate from gameplay; you rarely need to touch it.

## Testing
- `tests/autotest.sh`: host + 2 headless clients play one scripted round per outcome and check the rules and points. It must end `AUTOTEST DONE failures=0`. Logs go to `$TMPDIR/bodysnatch_autotest/`. It uses local UDP, so it must run outside the sandbox.
- `tests/run.sh tests/test_map.tscn`: checks the object layout (must print `MAP TEST OK`).
- Screenshots to check visuals (opens a window): `/Applications/Godot.app/Contents/MacOS/Godot --path . -- --debug --autotest=preview:top --shot=out.png` (views: top, monster, impostor, disguise, flash, lit; `--help=1` shows the controls panel).
- When a rule changes, update the scenario in `tests/autotest.gd` and the README (controls, assumptions).
- `debug.command` opens 3 windows (host + 2 clients) for playing alone.
