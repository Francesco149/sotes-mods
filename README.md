# sotes-mods

Francesco149's mods for *Fortune Summoners*, packaged for the
[**SotES Mod Loader**](../sotes-mod-loader). This repo is a **mod source**: it contains
a [`registry.json`](registry.json) the loader's launcher reads to install + update these
mods package-manager style. It ships as the loader's **default source**.

Adding this repo as a source in the launcher means you trust it to list honest files +
hashes; the launcher then verifies every downloaded file against the pinned `sha256`
(see [`../sotes-mod-loader/docs/REGISTRY.md`](../sotes-mod-loader/docs/REGISTRY.md)).

## Features

What the mods do, and how the pieces get into the game. They are Lua only, ship none of either game's files, and load side
by side. Enhancements come first; the Test Room and the Recettear crossover at the end are experimental.

### Display Settings (`display`) and Wardrobe (`wardrobe`)

Two new pages in the game's own **Options** (on the title screen, and F1 → System → Options in game), right after
*Graphics Settings*. They are the game's own options page — same frame, cursor, choice lists, help line and
*Default Settings* / *Cancel Changes* / *Save and Exit* buttons — with the mod's rows (loader API 1.14,
`mod.ui.native`).

**Display Settings** has seven rows, applied through the loader's graphics layer and kept between sessions:

| row | choices |
|---|---|
| Display Mode | Borderless, Windowed |
| Window Size | 1x up to the largest that fits the screen; drag the edge for anything between |
| Scaling | Pixel-perfect (whole multiples), Sharp (fills the screen, crisp pixels), Smooth (fills it, filtered) |
| Aspect Ratio | Auto (the screen's shape), 4:3 (original), 16:10, 16:9, 21:9 |
| HUD Position | Screen edges, 75%, 50%, 25%, 4:3 frame |
| Frame Rate | Auto (the screen's refresh), 60 (original), 120, 144, 165, 240 |
| VSync | On, Off |

**Widescreen** (16:10, 16:9, 21:9 or the screen's own shape): the game itself draws the wider view — more of the
world at the sides, the HUD at the screen edges (or anywhere back to the 4:3 frame), menus, message boxes and the
title kept in the middle, fades and cutscene bars across the whole width. **Frame rate** above 60 (up to the
screen's refresh): each picture is drawn between the last two game ticks, so scrolling and movement are smooth on
120 / 144 / 240 Hz screens while the game still runs at its own speed and its animations keep their own timing.

**Wardrobe** recolours Arche, Sana and Stella:

- Six regions each: hair, eyes, headwear, clothes, accent (Arche's cape, Sana's sleeves, the front of Stella's skirt), boots.
- 12 hair colours, 8 eye colours and 12 fabric colours, each next to *Original*.
- Eight presets for the whole outfit: Original, Crimson, Midnight, Forest, Snow, Sakura, Ocean, Sunflower.

The wardrobe page shows the character as you step the colours. The wardrobe rewrites the colour ramps of every field sprite sheet of the character (walking, sword swings,
pyjamas…) and lets the game decode them again, so the new colours show everywhere she is drawn in the field. Her
portraits (the HUD face, dialogue pictures) keep their original colours: they are paintings, not palette art.

### Navigator (`nav`)

Where to go next, without spoilers unless you ask. The route comes from full verified playthroughs of the game (170 steps),
and your own save's story flags pick the current one.

- **Next area**: one line under the minimap names the place to go to, nothing more.
- **Arrow** toward the objective, or toward the door that leads there.
- **Minimap** of the room: its walls, doors, people, unopened chests and save statues, read from the room's own map.
- **Area map**: `M` (L3 on a pad). A map of the cave, tower or town you are in that fills in as you explore: every room you have
  entered with its terrain, the ways between them, the ways not taken yet (`?`), where they leave the area, and you. What is
  explored comes from the game's own save, so it follows the save you load and already knows what you did before the mod.
- **Hints on request**: `H` (View on a pad) says what to do there and the way through; again, the solution.
- **World map**: `M` again. A parchment map painted by the mod and laid out from the game's own doors, with where you
  are, the objective and the route between them. The game itself has no world map.
- **Maps only, no spoilers**: *Quest Guidance* off removes everything about the quest and leaves places you have not been to
  unnamed. Or pick piece by piece: arrow, hint line, the objective on the minimap and on the maps, hints on the maps, unseen
  areas; markers for doors, chests, people and save points; the minimap's corner, size and opacity; what the map key opens. Two
  pages in the game's own Options (Special Edition), and the launcher's settings.
- Hides while a menu is open.

### Trainer (`trainer`), Loader Dashboard (`dashboard`), Auto-Load Save (`autoload`)

- **Trainer**, on every edition: god mode, heal, gold, dialogue skip, teleport to the cursor (`F7`), warp to any room, give any
  item, spawn and remove any character. Each action is the game's own mechanism.
- **Dashboard**: every built-in module of the loader with an on / off switch, and live party stats.
- **Auto-Load Save**: from the start straight into a save of your choice.

### Experimental: Test Room (`testroom`)

The mod the content API was built against: a new door in Arche's house leads to the Mod Hall, where
each character shows off one system.

- **The Mod Hall**: a new room made from the house's own tiles, with a guide, a merchant, an innkeeper, a warp mage, a bard
  and an arena master, each running one of the game's own systems from Lua: choices and a quiz, a shop, an inn with storage,
  warps, synthesized sounds, a fight with a reward. A bookshelf opens the game's book reader.
- **Bit**: a new character drawn from the mod's own sprite sheet, with a patrol and a 13-second dance to his own tune.
- **The Glitch Cube**: a new monster with its own sheet. It teleports, and splits in two when it dies.
- **A recoloured guide**, to show the smallest possible sprite change.

| piece | how it is injected | how native it is |
|---|---|---|
| Door, hall, arena | The house's map is edited in memory (one wall panel turned into a door) and new maps are built from its tiles; they are served through the loader's resource overlay, with new entries in the room table | Fully native |
| Shop, inn, storage, books, warps, quiz | Lua scripts calling the game's own shop, inn, storage box, book reader, warp and choice list | Fully native UI and rules |
| Bit and the recoloured guide | New sprite banks; Bit ships as a plain 8-bit BMP drawn for the mod | Native drawing; his patrol and dance are Lua moving a stock body |
| Glitch Cube monster | A new character type over the slime, with a new sheet in the slime's layout | Native AI and combat; the teleport and the split on death are Lua |
| Sounds and Bit's tune | Synthesized in Lua, played through the game's sound pools | Native playback |

Known limitations: a save made inside the new rooms will not load if the mod is removed; the hall has only been played by hand on the English
Special Edition (its automated test passes on all three editions).

### Experimental: Recettear: Tonkiness Branch (`recettear`)

A crossover with *Recettear: An Item Shop's Tale*. Recette and Tear open a branch of their item shop in
the storeroom behind Arche's family shop. You order stock wholesale from Tear, mind the counter while
customers walk in and haggle, level up as a merchant and pay off the branch's loan. It is optional and
never blocks the story: customers only come back after you have been out visiting other rooms.

**The shop**

- **Wholesale**: Tear takes orders by category; items and prices come from the game's own item table.
- **The counter**: customers walk in and pick something from your shelves, and you name a price. Under the customer's limit
  it sells, just under it earns a bonus, a little over gets a counter-offer, far over and they walk out.
- **Combos**: sales on the first price build one, and it multiplies the merchant experience.
- **Six merchant levels and eight kinds of customer** (Little Girl, Townswoman, Townsman, Old Gentleman, Louie, Guild Master,
  Charme, Alouette), each with a budget, a patience and favourite goods. The richer ones come as you level up.
- **The loan**: the branch's debt, paid off in instalments. Tear keeps your merchant record.

**What it adds to the game**

- A new door in the storeroom, the shop room behind it, and a cellar.
- Recette, Tear and the customers, with their own Recettear sprites and portraits, in the game's own dialogue box.
- Recettear's slime and mushroom in the cellar as real monsters: they fight, take damage, drop loot and show in the target
  window.
- 42 of Recettear's items as real items, with their own names, descriptions, numbers and icons, and a starter kit from Tear.
- Recettear's shop music in the branch, at the game's music volume (can be turned off).
- A one-time setup that asks first, with a security warning, and says exactly what it reads and writes.

#### The Hall of Trials

Recette can also send you into **the Hall of Trials**, Recettear's first dungeon, rebuilt as side-scrolling floors of this
game.

- **A new maze on every visit.** Recettear carves each floor as a maze on a grid of rooms; here the same maze stands upright:
  a grid of chambers joined by doorways, and by shafts you climb on jump-through ledges (and drop back down).
- **Five floors.** 1F and 2F are the Hall itself, brick halls drawn with the game's grey ruin tiles (pillars, friezes, a door
  where you came in, a stairway behind the circle). 3F and 4F are the caves under it, drawn with the Mountain Cave tiles.
  The fifth is the vault.
- **The magic circle** on each floor asks "Go to the next floor?"; the vault's circle leads home.
- **Recettear's monsters**: green and red slimes, kobolds and green ropers in their Recettear sprites, with the drops
  Recettear gives them. The green slime is as strong as this game's Green Slime; the rest keep Recettear's proportions and
  its growth per floor, so the Hall tops out early in the game.
- **Recettear's dungeon-1 treasure** in the game's own chests, in the maze's dead ends: more and better the deeper you go.
- **If the party falls**, the game's own Game Over runs as usual, and then Recettear's rule applies: everything you found
  down there is lost except one item, which Tear carries out with you.
- **Back at the branch**, Recette puts your finds on the shelves, and customers like Recettear's goods.

As in Recettear, the Hall has no boss: its last floor holds a treasure chest and the way out.

**You need your own copy of Recettear** (Steam). On first start the loader asks; if
you agree, the mod finds Recettear through Steam, converts the sprites, portraits and shop music it
needs (about 25 seconds) and stores them in `mod_data\recettear` beside the game. Decline and the game
starts without the mod.

How each piece gets into the game, and how much of it is the game's own code:

| piece | how it is injected | how native it is |
|---|---|---|
| New door and rooms | The storeroom's map is edited in memory (widened, one wall panel turned into a door) and two new maps are built from it; they are served to the game through the loader's resource overlay, and the rooms are added to the game's room table | Fully native: the game's own map loader, door zones, room transitions and camera. No custom rendering |
| Characters and monsters | Each is a new character type on top of a stock one (a townsperson, a slime). Their sprite sheets go into new sprite banks past the game's own | Native bodies, physics, AI, combat and drawing. Only the pixels and the animation frame lists are ours. Customers are walked to the counter by a Lua tick |
| Portraits | A new 24-bit sprite bank per character; the mod sets the dialogue runner's own portrait fields | Fully native: the stock dialogue box, its portrait slot and fade |
| Dialogue, menus, gifts | Lua scripts call the same scene functions the game's own conversations use | Fully native UI. The haggling and stock menus are the game's choice list, not a custom window |
| Shop rules, stock, loan | Lua. Progress is stored in the game's story flags, so it is saved with your save file | Custom logic; storage is native |
| Music | A WAV played by the loader through DirectSound; while it plays the loader tells the engine the room has no music, so the game fades its own out and back in | Not native: a separate audio stream. It follows the game's music volume setting |
| Sound effects | Synthesized in Lua and played through the game's own sound pools | Native playback |
| Recettear's items | 42 of Recettear's items (Tear's starter kit, the Hall of Trials' treasure and monster drops) become new item definitions added past the game's own item table, each a copy of the game's item of that kind (a sword, armour, a charm, a herb...) with Recettear's name, description, numbers and icon | Fully native: the game's own inventory, menus, equipping, item use, floor pickups, drop roll and save files. Nothing of the game's is replaced. The icons are added below the game's own icon sheet |
| The Hall of Trials | Each floor's map is generated in Lua (a maze of chambers, then painted with the game's own ruin and cave tiles: the same pieces, edge rules, one-way ledge cells and collision shapes the game's rooms use, read off those rooms) and served through the resource overlay before the floor loads. Monsters, chests, torches and the circle are ordinary map objects; the tables (monsters, drops, treasure) are read from your Recettear, and each monster's attack, defence, HP, EXP and coins are set as it spawns | Native: the game's map loader, collision, monsters, chests (and their "You found..." messages), drop roll, Game Over. The floor layout, the circle's prompt and the lose-your-finds rule are Lua |

Known limitations:

- Tested on the English Special Edition only (Wine and Windows). The old English
  edition and the Japanese edition have not been run with this mod.
- A save made inside the new rooms will not load if the mod is removed.
- You can put Recettear's goods from your bag on the shelves, but not the game's own items; Tear's wholesale stock
  is still the game's own items.
- The Hall of Trials has no Recettear floor events ("news"), traps or trapped chests yet, and its walls are the
  game's own tiles, not Recettear's textures.  The game's Game Over choices both reload a point from before the
  run (the Hall is entered by a warp): anything else done since then is undone, as with any Game Over.
- A save holding Recettear's items, loaded without the mod, loses those items (the game drops items it does not know).
- Customers and Recette's cast are side-view sprites standing on townsperson bodies: they walk and
  talk, but they are not party members and cannot fight alongside you.
- The haggling follows Recettear's idea (a price limit per customer, near-pin bonus, counter-offers,
  combos) with its own numbers, not Recettear's exact formulas.
- Under Wine the dialogue text can look unevenly spaced; that is Wine's rendering of the game's font, not the mod.

## Mods

| id | name | what |
|---|---|---|
| `display` | Display Settings | A Display Settings page in the game's own Options (loader api 1.14): widescreen on the game's own renderer, frame rates above 60 (interpolated, game speed unchanged), VSync, window size, scaling, HUD position. Released: `display-0.1.2` (needs the 2026-11-29 loader nightly or newer). |
| `nav` | Navigator | The next area, an arrow, a minimap, hints and solutions on request, an area map that fills in as you explore, a world map (loader api 1.16). Released: `nav-0.1.1`; 0.2.0 (area map, maps-only mode, settings pages) is not released yet. The room layout and the tile table are generated: `tools/nav/`. |
| `wardrobe` | Wardrobe | Recolour Arche, Sana and Stella (loader api 1.15): per-region colours or whole-outfit presets from a Wardrobe page in the Options, with a live preview; every field sprite of hers is recoloured. Released: `wardrobe-0.3.1` (needs the 2026-11-29 loader nightly or newer). |
| `dashboard` | Loader Dashboard | The **stock loader UI**: every built-in `mod.game.*` module with an enable/disable toggle (a crash valve), persisted, + live roster stats. Recommended default. |
| `autoload` | Auto-Load Save | Launch straight into a save (config: `slot`). Orchestrates the loader's `mod.game.save` op. |
| `trainer` | Trainer | God mode / heal / gold / teleport to the cursor (F7) / warp to any room / give any item, every edition — over the loader's sandbox ops (api 1.6). Panels in the loader UI; `_G.trainer` for agents. Released: `trainer-0.2.0`. |
| `testroom` | Test Room | Experimental: proof of concept for custom content (loader api 1.11): a new door in Arche's house leads to the Mod Hall, a new room built from stock tiles where NPCs drive the game's own systems from Lua (shop, inn, books, warps, synthesized sounds), plus custom sprites — a recoloured NPC, Bit (a new character type under its own code, placed by the map: own sprite sheet + animations + a 13-second dance to his own tune) and the Glitch Cube (a new monster type: own sheet + Lua behaviours). The custom sprites live in sprite banks past the game's own. Maps are built at load from your own game data; the only shipped art is the mod's own (`bit.bmp`, `cube.bmp`, drawn by `art/make_art.py`). Released: `testroom-0.4.1`. |
| `recettear` | Recettear: Tonkiness Branch | Experimental: a Recettear crossover (loader api 1.13): Recette and Tear run a branch of their shop behind Arche's family shop — wholesale stock, customers who haggle, merchant levels, a loan, Recettear's own items added as new items, and the Hall of Trials (Recettear's first dungeon as a new maze of brick halls and caves every visit, with its monsters, treasure and lose-your-finds rule). Sprites, portraits, item icons, tables and music are converted once from your own copy of Recettear. See Features above. Released: `recettear-0.4.1` (loader 0.1.0+; with 0.1.2+ it stays off quietly when Recettear is not installed). |

## Status

**WIP.** `autoload`, `dashboard`, `trainer`, `recettear`, `testroom`, `display`, `wardrobe` and `nav` have loader-based releases
(`autoload-1.0.0`, `dashboard-1.0.1`, `trainer-0.2.0`, `recettear-0.4.1`, `testroom-0.4.1`, `display-0.1.2`, `wardrobe-0.3.1`, `nav-0.1.1`).

## Releases

Each mod version is published as a **GitHub release** on this repo, tagged `<id>-<version>`
(e.g. `autoload-1.0.0`), with the mod's files (`init.lua`, `mod.toml`, …) as the release
assets. `registry.json` points each version's `files[]` at those assets and pins their
`sha256`, so the launcher verifies every download against the hash it trusts.

This repo is both the **source** and the **registry**, but they're independent: a download
`url` can point anywhere, so another mod dev may keep a repo as a **registry only** and host
the mod source + files elsewhere (any GitHub release or CDN). You trust the registry you add;
the pinned hashes guarantee integrity regardless of who hosts the bytes.

## Layout

```
registry.json     the mod source manifest (the launcher reads this)
mods\<id>\         each mod's source (init.lua + assets), when ported
```
