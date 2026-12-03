# UI requests (sim ⇄ client)

The key to M2. CDDA asks for input from deep inside game logic and blocks until it gets an answer. In libcdda
the sim runs on its own thread; each blocking call below is replaced (behind `// FP3D:` hooks) by "post a
request, wait for the answer". The client shows a generic widget (block E3) and sends back `answer`. Native UIs
(block G) later take over specific request kinds without touching the sim.

| Request kind | Payload to client | Answer | CDDA call sites to route |
|---|---|---|---|
| `yes_no` | text | bool | `query_yn` (output.cpp) |
| `popup` | text, options (ok / any key) | key/ok | `popup`, `query_popup` |
| `menu` | title, text, entries [{id, label, enabled, hotkey, description}], selected (index into entries of CDDA's highlighted entry: the caller's choice, or the next enabled entry after it; -1 when none is enabled) | entry id or cancel | `uilist` (uilist.h) |
| `string` | title, description, default, max_len | string or cancel | `string_input_popup` |
| `number` | title, min, max, default | int or cancel | `string_input_popup` (numeric) / `query_int` |
| `direction` | prompt, allow_vertical | dir or cancel | `choose_direction`, `choose_adjacent` |
| `target` | mode (look/aim/throw/spell), range, candidates [uid/pos] | pos/uid or cancel | `target_handler`, `look_around` |
| `item_select` | title, items [{handle, name, count, location}], multi | handles (+counts) or cancel | inventory selectors (`game_inventory`) |
| `key` | context name, allowed action ids | action id | `input_context::handle_input` when no other kind fits |

### Implemented (`cdda/src/fp3d/bridge.h`)

| `request_kind` | Hooked at | Answer fields |
|---|---|---|
| `key` | `input_context::handle_input` (context = input category, `actions` = registered actions); raw `input_manager::get_input_event` reads use context `RAW_KEY` | `action` (must be in `actions`; cancel → `QUIT` if registered) |
| `menu` | `uilist::query` (entry id = retval) | `entry` or cancel |
| `popup` | `query_popup::query` (covers `query_yn`, `popup`) | `action` (one of `actions`) or cancel |
| `string` | `string_input_popup::query_string` (default text in `entries[0].label`) | `text` (control chars stripped, capped) or cancel |
| `number` | `string_input_popup::query_int` / `query_int64_t` and `edit( int / long )`, so also `query_int` (output.h): `title`, `text` (description), `min`, `max` (the caller's type's range, never beyond ±(2^53 − 1), so a float64 holds them exactly; usually the whole int range, CDDA checks its own limits afterwards), `default` (the text shown, else 0, within the range) | `number` = an int (a float is refused) from `min` to `max`, or cancel. Out of range or no `number`: asked again with `status` "enter a whole number from … to …", 8 asks at most, then it counts as cancel. Cancel: `query_int` gives nothing, `edit` keeps the old value. Since 2026-11-16 (before: a `string` request). |
| `item_select` | `inventory_pick_selector::execute` (eat, wield, read, …), `ammo_inventory_selector::execute` (the ammo to reload with). `title` is CDDA's title for the list, e.g. "Refill vehicle tank (60 L)" ("" when it sets none; sent since 2026-11-23) | `entry` or cancel |
| `item_multi` | `pickup_selector`, `inventory_drop_selector`, `inventory_multiselector` `execute` | `picks` [(entry, count 0 = all)] or cancel |
| `direction` | `choose_direction` / `choose_adjacent` (`text` = "Open where?", `origin`, `allow_vertical`) | `pos` = relative vector, each axis −1..1 (z 0 unless vertical); anything else = cancel |
| `target` | `game::look_around` (`mode` look / zone / peek) and `target_ui::run` (`mode` fire / throw / throw_blind / turrets / turret_manual / reach / spell / select) | `pos` = absolute square (clamped by CDDA's cursor rules) and/or `action` from `actions` (FIRE, AIM, STOPAIM, aim shots, SWITCH_MODE, …); a square with no action asks again with the new `status`; cancel = abort |
| `world_setup` | `fp3d::run_world_setup` (`cdda/src/fp3d/worldgen.h`), for a fresh world started with `start_new_game(..., world_setup = true)`, before character creation | `text` = JSON `{"sliders": {id: level}, "options": {id: value}, "mods": [ids]}` (cap 16 KB; omitted parts keep defaults). The request's `text` is the catalog: `sliders` (CDDA's WORLDGEN option sliders: id, name, default, levels with name/description), `options` (shown world settings: id, name, tooltip, type bool/int/int_map/float/string_select/string_input with value, min/max/step or choices or max_length), `mods` (usable, non-obsolete: id, name, description, category, core, dependencies, conflicts) and `default_mods`. Sliders apply first, options on top; hidden options only through sliders; dependencies are added (core first); exactly one core mod; conflicts refused. Bad answers are asked again with `status`; cancel ends the start (`ended`, `cancelled`; nothing was written). Client: `WorldSetup` model + `WorldSetupRequestWidget`. |
| `shot` | `projectile_attack` (ballistics.cpp), once per projectile of a trigger pull whose FIRE answer had `shot.fly` (see below). `shot_error` (arcmin CDDA rolled for this projectile), `shot_angle` (degrees 0..360, which way off the sight line: 0 up, 90 the shooter's right), `dispersion` (arcmin, the max), `origin`, `cursor`, `range` | `shot` = {end, hit_uid, part, quality} where that bullet went, or cancel (CDDA rolls it) |
| `swing` | `melee_attack_abstract` (melee.cpp), once per aimed strike (`fp3d_attack_<hand>_aim_<DIR>`, see Melee below): `origin` (the avatar's square), `cursor` (the creature struck), `range` (its distance in squares), `mode` ("main" or "off") | `shot` = {end: the cursor square, hit_uid: that creature, part, quality (ignored)}, plus an optional `action` "down", "stun" or "disarm" that calls a technique family; or cancel: CDDA picks the part |
| `chargen` | `fp3d::run_chargen` (`cdda/src/fp3d/chargen.h`), at a new game started with `start_new_game(..., chargen = true)`, before `start_game` | `text` = the choices as JSON (cap 16 KB): `scenario`, `profession`, `backgrounds` [ids; omitted = CDDA's default], `str`/`dex`/`int`/`per`, `traits` [ids, besides the locked ones], `skills` {id: level}, `name` ("" = random, held to the same input validation: picked again, also when a character of that name is saved in the world already, then `Survivor` (numbered when taken); input validation: plain text, trimmed and cut to 64 bytes, not starting with `#`, no `/`, `\`, `..` or control characters, else asked again with the reason in `status`; the same for a name given with `template`), `male`, `age`, `height`, optional `save_template` (name: also saves it as a CDDA template). Or just `{"template": name, "name": ""}` to start from a template the catalog's `templates` lists, or `{"delete_template": name}` to delete one (re-asked with a fresh catalog and `status` "deleted template …"). The catalog's `template_choices` gives each template's contents in the answer format, for editing. The request's `text` is the catalog JSON (pool rules, `skill_costs`, ranges, `scenarios` with their `professions`/`backgrounds`/`extra_traits`/`forbidden_traits`/`locked_traits`, `professions`, `backgrounds`, `traits` with `points`/`starting`/`cancels`/`types`, `skills`); invalid choices are asked again with `status` saying why; cancel ends the start (`ended`, `cancelled`; a world this start made is deleted again). Points are only enforced with CDDA's `multi_pool` option (default `story_teller` = freeform). Client: `Chargen` model + `ChargenRequestWidget`. |

Target requests carry `origin`, `cursor`, `range`, `status` ("" or bad_target / out_of_ammo / out_of_range)
and `candidates` (absolute squares of visible creatures; hostiles only when aiming; capped at 256). A peek
(`mode` peek, CDDA's `peek` action after its direction request) offers CDDA's blind throws as `actions`:
`throw_blind` (CDDA then asks what to throw with an `item_select`) and, while something is wielded,
`throw_blind_wielded`; either is answered without a `pos` and is followed by a `target` request in `mode`
throw_blind for where it goes. An action the request didn't offer is ignored (a look with no square). CDDA has no
blind fire.

Client aiming (AimController): the 3D view picks `pos` with a camera ray (click a creature or square, a
second click or F / pad R1 fires); holding RMB in first person aims with a centre crosshair like an FPS (attack
modes only) and LMB fires with the primary action (FIRE, else CONFIRM / SELECT). CDDA still checks range and
line of fire.

Client-flown shots (`cdda/src/fp3d/shot.h`). Fire-mode target requests with a gun also carry `dispersion`
(arcmin: the max error after aiming in the current aim mode, as CDDA's aim panel predicts it),
`dispersion_typical` (arcmin, the average; both only when > 0) and `weapon_wielded` (the gun is the avatar's
wielded item and its current mode fires the gun itself, not a gunmod; the client flies shots only then).
Off-hand guns and fire modes (2026-12-01, `cdda/src/fp3d/held.h`): `hand` is "main" or "off", which held gun
aims ("" for anything else: a turret, a bionic's gun), and `gun_mode` its current mode id (snapshot.md
`gun_mode_view`); `weapon_offhand` is `weapon_wielded` for the off-hand gun. `SET_MODE` with the mode id in the
answer's `text` switches the aimed gun's mode without CDDA's menu (CDDA's switch: no time; range and ammo follow;
a reach mode leaves aiming, as in CDDA); an id the gun has no mode for changes nothing (a message says so). The
next target request shows the result. CDDA keeps one aim per character, so one target request aims one gun.
When the other hand holds a gun too, the request has `other` = {hand ("main" or "off"), gun_mode, and while it
can fire: dispersion, dispersion_typical (arcmin, that gun fired now from the aim reached so far, as fire_gun
rolls it; each only when > 0)}, and the actions hold `SET_MODE_OTHER` (its mode, as SET_MODE) and, while it can
fire, `FIRE_OTHER`: it fires from that same aim. FIRE_OTHER is offered only when CDDA would let that gun fire now in its current mode (its fire checks,
one hand for an off-hand gun, a RELOAD_AND_SHOOT gun already loaded, not ruined or overheated) and it reaches
the cursor; the answer is checked again at the square it moves the cursor to (else nothing happens). It fires at
once, never aim-and-shoot, with CDDA's costs for that gun (moves, recoil, ammo, skill), then the same gun aims
on (CDDA's AIM_AFTER_FIRING) with the aim the shot's recoil left. CDDA's checks as it fires (a jam, a quick fix
of a simple fault) still apply, with their messages. Holding both triggers: answer FIRE for the aimed gun and
FIRE_OTHER for the other, one per request; each shot spoils the shared aim. A FIRE (or aim-and-shoot) answer may carry `shot` = {end:
Vector3i (absolute square where the bullet stopped), hit_uid (creature hit, 0 = miss), part (character body
part id like head / arm_l, or monster weak point id like head / eye / leg; "" = CDDA picks), quality (float 0
dead centre .. 0.99), fly (bool, anything else = false)}. CDDA's dispersion roll decides every projectile:
- The answer is stored only for a fire-mode answer that fires the avatar's wielded gun and isn't a cancel, and
  holds only for a trigger pull of that gun at that answer's square; throws, turrets, spells, gunmod modes and
  NPCs never use it. Aiming that ends without a shot (cancelled, interrupted, aborted) drops it. Without `fly`,
  its outcome applies to the trigger pull's first projectile only, on the game turn of the answer (an aimed shot
  that fires on a later turn drops it).
- With `fly`, each projectile (each round of a burst; a shotgun shell is one, see Pellets) sends
  one `shot` request with the error CDDA rolled (at most 1800 arcmin); the client turns its sight line by it,
  flies that bullet against the figures it already shows (a `shot` request comes with no new snapshot, held update or range operations: the next other request brings them) and
  answers with `shot` {end, hit_uid, part, quality}. The sim waits for one answer per projectile. A trigger
  pull asks for its first 8 projectiles only; later rounds of a long burst take CDDA's own path, unasked (their
  `projectile` events still come). A cancel, a
  missing `shot` or one that fails the checks leaves that projectile to CDDA's own path (the FIRE answer's
  outcome is not used with `fly`).
- Checks: quality finite (clamped 0..0.99); a hit names the cursor creature or a hostile candidate (still hostile
  when the shot flies), alive and seen now (the bullet stops at its square); a miss's `end` is in the bubble; the square is on the shooter's z, in
  front of it, within the gun's range for the avatar, and near the line: within 1 square of the line to the
  cursor (FIRE answer) or 1.5 squares of CDDA's deviated line (shot answer: the line turned by
  shot_error * sin(shot_angle) to the shooter's right). Anything else is ignored and CDDA's own path runs.
- Outcome: a client hit counts only if the creature's own roll hits: CDDA's roll for the aimed square's creature;
  for another creature, its square's distance off the projectile's line against its ranged size: CDDA's deviated
  line combined with the error's vertical part (shot_error * cos(shot_angle)) over the distance along it (shot
  answer), or the aim line plus the whole error in the worst direction (FIRE answer), never better than CDDA's roll
  for a creature a projectile meets on the way (at least 0.4); a HARDTOHIT character: the worse of two rolls, as
  CDDA does. goodhit = max(that roll, quality); when the roll misses, CDDA's own path runs and that creature, its
  roll made, isn't rolled again if the path meets it.
- A client miss never picks the path: CDDA's own runs (its near miss along the aim line with its overshoot, or its
  wild miss with its angle and distance scatter, so a grenade aimed at an empty square doesn't land on the
  cursor); `end` is only checked. After a shot request, CDDA's wild miss turns to the side that request's angle
  showed instead of its coin flip. Other creatures on the path get CDDA's rolls, the aimed one no better than
  CDDA's own (a CDDA miss stays a miss). The client can make a shot worse, never better.
- Pellets: a shotgun shell's `shot` request also carries `pellets` (Array of floats, at most 32): each pellet's
  turn off the shot's line, arcmin (+ = the shooter's right, at most 1800), CDDA's own spread roll for it. The
  answer may carry `pellets` too: one `{end, hit_uid, part, quality}` per pellet in that order, `{}` for a pellet
  not flown (the client flies each along the shot's line turned by its turn). Each pellet is then checked and
  rolled as a projectile of its own along the deviated line turned by its spread (the aimed square's creature:
  CDDA's roll plus the pellet's spread over the distance, as CDDA rolls pellets); a pellet without a usable answer
  takes CDDA's own path. Without `pellets` in the answer the whole shell spreads around the answer's one outcome.
- Bullet paths (FP3D games, any shooter's single bullet; `cdda/src/fp3d/bullet_paths.h`): a bullet goes on through
  a body it hit with its damage less what the body stops by size (tiny 5, small 10, medium 20, large 35, huge 55),
  when 5 or more is left; a bullet a wall stops may glance off its face below 25 degrees (chance 0.8 at 0 falling
  to 0 at 25), keeping half its damage, for up to 20 squares; the `projectile` event's path shows the bounce. A
  client hit no longer ends the path at its creature: it overshoots as CDDA's shot at a creature does. Soft cover
  is CDDA's own (map::shoot: furniture and terrain with `shoot` data let a bullet through, losing damage); the
  client's bullet flies through furniture and claims what is behind it, and CDDA's path decides.
- Part: looked up by name (body parts of the character, weak points of the monster's type; 64 bytes max); it
  only weights CDDA's pick: CDDA picks first, then the client's part replaces it on a roll against its own hit
  chance (weak point: `weakpoint::hit_chance` / 100; body part: its share of the body's hit size) times
  1 + 3 * (1 - goodhit), at most 1. Ignored on other requests.
Anything else (ammo, recoil, noise, time, damage, armour) is CDDA's.

Melee (`cdda/src/fp3d/swing.h`): an aimed strike's swing asks one `swing` request (a technique's extra hits inside
it ask nothing; plain strikes, bump attacks and other melee never ask). CDDA still rolls the hit. An answer whose
`end` is the cursor square and whose `hit_uid` is the creature struck, with a part, weights CDDA's part pick when
the swing hits, as for shots: the part's own chance times 1 + 3 * (1 - goodhit), goodhit 0 for a critical, else
1 / (1 + hit spread / 10). Anything else (a cancel, another creature or square, no part, an unknown part) leaves
CDDA's pick. The same answer's `action` may call a technique family: exactly "down", "stun" or "disarm", read
after the control-character strip (Rules); any other text is no call. It counts only on an answer for the creature
struck on its square, which then needs no part. On a hit, the techniques of that family CDDA lists for the
weapon, style and limbs are tried first, each by CDDA's own checks (skill, critical, conditions); one it allows
is used, else CDDA picks as always. A call never names or forces a technique. The hit's `attack` event says
which technique was used (events.md). A swing request comes with no new snapshot or held update, like `shot`.

Every request carries `turn` (game turns since the cataclysm), `paused` and `pause_reason`. The main game loop's
request (`game::get_player_input`) is `timed`; every other input loop that polls with a timeout gets `TIMEOUT`
without asking (`fp3d::poll_report()` counts them). While the bridge is active, `ui_manager::redraw`,
`refresh_display` and `curses_drawwindow` draw nothing, and CDDA's own SDL window exists but is hidden (game
code calls its tile renderer directly).

### Clock (block D3: `fp3d::set_clock_mode`, `set_timescale`, `set_paused`)

- **Turn-based** (default): the sim waits for the player, like CDDA.
- **Real time**: each turn lasts 1 s / timescale (0.25–16) of wall time. `do_turn` waits out the rest of the
  turn; a `timed` request still unanswered when the turn ends expires (the answer comes back `timed_out`) and the
  player waits (`pause`). A late answer to an expired id is ignored: the client re-sends its action to the next
  request. Activities and sleep fast-forward: no request comes then, and the client gets a snapshot about
  every 0.5 s of real time (`player.activity` and `player.asleep` say what is going on).
- **Pause** stops turns in both modes (at the next turn boundary; a pending request doesn't expire). The sim
  auto-pauses real time when a new hostile comes into view (`pause_reason` "hostile spotted"; where CDDA's safe
  mode would stop you) unless the client turned that off (`set_auto_pause_hostiles`); only the client resumes.
  CDDA's safe mode itself is off in FP3D games, new and loaded (`safemode` toggles it).
- **Interrupt**: `fp3d::interrupt()` stops the current activity or auto-travel (CDDA confirms with a popup
  first). Refused (false) while the main loop waits for input with nothing queued or while paused; dropped if
  nothing took it by the main loop's next wait for input.

### Driving (2026-11-19)

`control_vehicle` is CDDA's own action. On a vehicle's controls (boarded) it takes them: with the engine off it
starts the engine first (CDDA's activity, it can fail with CDDA's message), then the snapshot's `player.driving`
is true. Its questions come as normal requests: "You can't drive because you have to wield a ...  Put it away?"
(popup), the theft question for someone else's vehicle, the hotwire menu for a locked one, "Control vehicle
where?" (direction) when the character doesn't stand on controls and more than one set is next to it. While
`player.driving`, the eight step actions drive instead of walking, as in CDDA. `UP` and `DOWN` change the speed the
vehicle is set to reach by 4 mph a step (below none: backwards) and take no time: the vehicle speeds up or slows
down as turns pass, so send `pause` (or anything else that takes a turn) to let it. `LEFT` / `RIGHT` steer 15
degrees and take time; the diagonals do both. A timed request still comes every turn. The speed it is set to
reach is not in the snapshot. `control_vehicle` while driving opens CDDA's vehicle menu (a `menu` request): "Let go of
controls" keeps the engine running, "Stop driving" turns it off too. `player.vehicle` is the uid of the vehicle
the character is on, in `vehicles`; a moving vehicle's `velocity` is m/s (one square a turn per 1.788 m/s).
The character's square is that vehicle's `pos` plus one part row's (dx, dy, dz), not a fixed offset from `pos`:
CDDA moves a vehicle's `pos` to its turning point once it rolls.

### Peek, for leaning (2026-11-19)

CDDA's peek looks around a corner from the square next to the character. For a lean the client names the square
with the action: `queue_action_at("peek", square)`, `square` = the character's square plus one step in one of the
8 ways. CDDA's "Peek where?" prompt (a `direction` request) then does not come. (`queue_action("peek")` alone
still asks it.)

- CDDA charges two turns of moves when the peek starts, stands the character on that square for seeing only, and
  asks a `target` request with `mode` "peek". The snapshot taken right before that request is the view from the
  peeked square: `player.pos` is the peeked square and `player.peeking_from` is the square the body is on. Draw
  the body at `peeking_from`.
- The peek lasts as long as that request is open. The game stands still meanwhile: no turn passes and no queued
  action is taken. `answer({id, cancel: true})` ends it: the character is on its own square again, the two turns
  pass, and the next snapshot has no `peeking_from`.
- The request offers `throw_blind` (and `throw_blind_wielded` with something in hand): CDDA's blind throws from
  the peek. A lean never sends them.
- Nothing happens, with no request and no cost, when CDDA doesn't peek there: a `message` event "You can't peek
  around corners while you're in your shell." or "... while you're riding."; "Never mind." for a square that is
  not next to the character; and no message at all for an impassable square (a wall, a closed door). A square
  out of range is not queued (`queue_action_at` returns false). So a refusal shows as: the next request is a
  timed one and no peek request came.
- The character's own square while it crouches is CDDA's stand-up peek: it stands up to look over cover and
  crouches again when the request is answered.

### Action queue (block B5: `fp3d::queue_action`, `clear_actions`, `queued_actions`)

The client doesn't have to catch each `timed` request: it can queue main-loop actions (names as in a timed
request's `actions`) at any time, up to 32 (`queue_action` returns false when full). The sim takes one per timed
request before waiting, under the lock that posts the request, so the client only ever sees a timed request when
the queue is empty. Nothing is taken while paused. An action that isn't valid there is dropped with a `message`
event ("Can't do that here: …"). The main loop has an action allow-list (a timed request's `actions` lists it): the eight steps, `LEVEL_UP`, `LEVEL_DOWN`, `pause`, `toggle_run`, `toggle_crouch`, `open`, `close`, `smash`, `examine`, `pickup`, `grab`, `butcher`, `look`, `peek`, `control_vehicle` (2026-11-19, see Driving below), `inventory`, `apply`, `wear`, `take_off`, `eat`, `read`, `wield`, `reload_weapon`, `unload`, `throw`, `fire`, `drop`, `wait`, `sleep`, `safemode`, `save`, `SUICIDE`, every `fp3d_...` action, and `debug` (CDDA's debug menu) only in a range game while cheats are allowed; its export and import entries don't run in FP3D ("Not available here."). Any other CDDA action is dropped the same way. Bounded polling: a CDDA screen that only polls for input (it never waits for the client) is told `QUIT` after 256 polls with no request between; if it goes on polling it gets a blocking `key` request at 1024. Auto-pause clears the queue. Menus and other untimed requests are still answered
with `answer()`. `queue_action_at(action, square)` queues an action for one square next to the player: CDDA's
adjacent-square prompt (open, close, examine, ...) takes that square and asks nothing, or does nothing with its
"nothing ... nearby" message when it doesn't allow it there; it is dropped when the main loop next waits. Asking again after a bad answer keeps the request `timed` (fixed in B5: it used to lose the flag).

Threads: the sim runs on its own thread; the client polls `wait_request( 0 )`, `latest_snapshot()` and
`drain_events()` from its frame loop and never blocks. All of them are mutex-guarded handoffs.

Verified by `fp3d-sim-test`: a real `start_game()` character opens a door (`direction`), picks up an apple
(`item_multi`), eats it (`item_select` + `popup`), looks (`target`/look), throws a rock at a square
(`target`/throw + FIRE), waits 5 minutes (`menu`, 300 turns of activity), runs 3 real-time turns at 4×, is
auto-paused by a zombie and resumed, then saves, quits and reloads with the world intact. Then it queues a bad
action and three `pause`s with the zombie still in view (all run, 3 turns pass, no answers; safe mode is off),
checks the queue waits while paused and refuses a 33rd action; then checks safe mode is off in the new and the
loaded game, `safemode` turns it on and off, and real time runs on past a new zombie with auto-pause off.

Rules
- One outstanding request at a time per sim thread; requests carry an `id`; answers with a wrong id are ignored.
- Every request has a **cancel** path; the client shows it, and closing the window sends cancel.
- Answers are validated (entry id exists and is enabled, number in range, handle was offered). Strings are length
  capped and stripped of control characters; coordinates beyond ±2^28 are dropped.
- Text is CDDA's own colour-tagged text (`<color_x>`); the client converts tags to rich text
  (`client/scripts/ui/cdda_text.gd`; the renderer is `client/scripts/ui/request_ui.gd`).
