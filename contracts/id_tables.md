# Id tables (sim → client, once per world)

What the ids in snapshots and events stand for: names, classic symbols and colours, `looks_like` chains for model
lookup, and the rules the mesher needs (flags, connect groups, open/close pairs). Implemented in
`cdda/src/fp3d/id_tables.h` (block B6). Built on the sim thread after a world's data loads (`fp3d::boot_world`
does it); the client reads `latest_id_tables()` (a `shared_ptr<const id_tables>`), or the JSON.

**Generation.** Every build bumps `generation`; each snapshot carries the `ids_generation` its indices belong to.
On a change the client drops everything it cached by index. Building also forgets the snapshot state (revisions,
uid map), so the next snapshot starts over.

**Stable session indices.** Building empties the session tables and refills `itype`, `mtype`, `vpart`,
`weather`, `body_part`, `move_mode` and `damage_type` with every id CDDA has, sorted. The same data (game version
and mods) gives the same indices every session, so a client or tool can cache by index. `activity`, `sound` and
`explosion` stay first-come (events add to them); an id CDDA creates later is appended.

| Table | Index | Fields |
|---|---|---|
| `ter`, `furn` | CDDA int id (0 = t_null / f_null) | id, name, symbol, color, looks_like, examine (CDDA's examine action id as the game data names it, e.g. "fireplace", "water_source", "workbench", "gaspump"; for a data-driven examine its actor's type, e.g. "cardreader"; "" when examining does nothing; letters, digits and `_` only, at most 64 bytes; for the crosshair prompt's word), move_cost (ter: 0 = impassable; furn: modifier, -1 = impassable), coverage, light_emitted, transparent, flags, connect_groups, connects_to, rotates_to, open, close, roof (ter only) |
| `trap` | CDDA int id (0 = tr_null) | id, name, symbol, color |
| `field` | CDDA int id (0 = fd_null) | id, looks_like, priority, level_names, level_colors (per intensity, 1 = index 0) |
| `itype` | session index (0 = none, empty) | id, name, symbol, color, looks_like, category, phase (CDDA's phase of the type: "solid", "liquid", "gas", "plasma", or "" when none is set; a client that shows liquids sloshing reads this, not the symbol), volume_ml, weight_g, gun (guns only: the skill it uses, e.g. pistol, rifle, shotgun, smg, archery, launcher), gun_ammo (guns only: first ammo type, e.g. 9mm, 223, shot), gunmod_location (gun mods only, 2026-11-17: CDDA's location id, e.g. "sights", "underbarrel", "stock mount"; letters, digits, space, _ and -, up to 32 bytes; left out when the id is anything else, never ""), mod_locations (guns only, 2026-11-17: the gun type's own slots as [[location id, how many], ...]: the first 16 kinds with a plain id and at least one slot, how many 1..16 (a mod's gun with more is cut to that); left out when there are none; an installed mod can add slots, so for the gun in hand read the snapshot's `wielded_gun.slots`), heal (items with CDDA's heal use only, 2026-11-18: what first aid with it does to a body part, a sum of 1 bandages a hurt part, 2 disinfects it, 4 stops bleeding, 8 treats a bite, 16 treats an infection, 32 gives hit points back; 0 when it has the use and none of these; left out for every other item, pills and painkillers included: those are eaten. `consume` with such an item is first aid, see bridge_api.md), weapon (2026-12-21, click-to-use: 1 for a gun or a type with a CDDA weapon_category, so its click keeps striking; left out otherwise), main_use (2026-12-21: what CDDA's use of a held item of this type does: 1 eats, drinks or takes it, 2 reads it (a book), 3 runs one of its use actions; left out for none), uses (2026-12-21: how many CDDA use actions it has, 1..32; left out for none; the `use` item op's "menu" lists them), arm (2026-12-29, explosives: 1 a click's use arms it (it is a CDDA bomb, flag BOMB, or its first use turns it into an armed type: a grenade's "Pull pin", a molotov's "Light rag"), 2 armed (a countdown that does something, CDDA's NPC_THROW_NOW, or a bomb's armed form); never by names; left out for none), use_name (2026-12-29: what a click does in CDDA's words: "eat", "drink" or "take" for a comestible, "read" for a book, else its first use's menu name such as "Turn on"; one clean line of at most 24 characters; left out when there is none or CDDA would show its menu), pockets (only when it has container pockets: the type's own ones in the order item actions number them, `pocket`; an item can gain more at run time, after these; cap 32; each {name (often left out), volume_ml, max_weight_g, max_item_ml (left out = only the volume), flags: 1 rigid, 2 watertight, 4 airtight, 8 holster, 16 open container, 32 sealable, 64 some ammo only, 128 some items/flags/materials only, 256 the player can't use it}) |
| `mtype` | session index | id, name, symbol, color, looks_like, size (CDDA's creature_size: 1 tiny, 2 small, 3 medium, 4 large, 5 huge), hp, speed (100 = human), volume_ml, weight_g, species, bodytype (CDDA's body type: human, dog, insect, snake, bird, fish, blob, ...; may be empty), weakpoints (weak point ids: head, eye, arm, leg, ...; cap 32) |
| `vpart` | session index | id, name, color, looks_like, location, item (the `itype` index of the item the part type is made from: installing it uses one up, removing it yields one; 0 none; several part types can share an item; since 2026-11-24, see `vehicle_work.md` "From an item in hand"), flags |
| `weathers` (JSON `weather_types`) | none: a list sorted by id, at most 128, without "null" | id, name (at most 40 columns, no colour tags): the weather cheat's choices (`bridge_api.md` `get_weather_types`, 2026-11-13) |

Symbols are UTF-8; CDDA's line-drawing pseudo symbols (walls) come out as "". Colours are CDDA colour names
(`c_light_gray`). Names are translated text from the game data (or mods): show them as plain text, never markup.

## JSON

`fp3d-headless <snapshot.json> [z_below] [z_above] <ids.json>` writes the tables as one object: `generation`,
`ter`, `furn`, `trap`, `field`, `itype`, `mtype`, `vpart` (arrays of objects with the fields above, by index),
`weather_types` (newer bridges only), and
`tables` (every session table's names, by index). Mock: `mock/id_tables.json` (~2.7 MB, same generation as
`mock/snapshot_town.json`).

## Done-when (B6)

`fp3d-ids-test`: table sizes match CDDA's factories with null at 0, `t_wall` joins walls, door open/close pairs,
session tables sorted and identical after a rebuild (next generation), every id in a town snapshot resolves, and
the JSON parses back with the same sizes.
