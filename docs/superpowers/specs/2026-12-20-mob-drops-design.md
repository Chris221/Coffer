# Mob drops: which mob, and where

Approved approach: a drop record per item (option 1 below). Shown in Coffer's window only.

## Why

When an item from mob drops sells well, Chris wants to know which mob dropped it and where, so he can go back and farm it again. Coffer already knows the corpse each looted item came from (the loot window gives its id) and the zone it was looted in (kept for the Board since PR 1). It doesn't keep which kind of mob it was or the area within the zone.

## Goals

- For every item looted from a mob, from now on: the kind of mob, its name, the zone and the area within the zone (the minimap's subzone text, such as "The Molsen Farm"), and how many.
- Hovering an item on the Earned tab shows who dropped it for you, most drops first.
- The Log's sale hover names the mob when every item in that sale came from one kind of mob.

## Not doing

- The game's own item tooltip (bags, auction house, chat links). Coffer's window only.
- Skinning, herbs, ore, fishing, chests and pickpocketing. Mob drops only (loot whose origin is `mob`).
- Loot from before the update: it never recorded the mob.
- Sharing it: drop records never go on the Board or over addon messages.
- Following the range and character buttons. The hover is your whole history across all characters.

## Approaches considered

1. **A drop record per item (chosen).** A small table, item → mobs, filled at pickup. The Earned hover reads it whatever range or character is picked. The mob also rides on the item's tally entry to its sale, like the zone does, for the Log. Cost: the hover doesn't follow the range buttons, which doesn't matter for "where do I farm this".
2. **Follow the range buttons.** Put the mob into the Earned buckets' item totals. Changes the totals every tab reads, for no gain in "where to farm".
3. **The Log only.** Smallest. You'd have to read sale by sale.

## What is recorded

- **The mob.** A loot slot's source is a GUID (`GetLootSourceInfo`). For a `Creature-…` GUID, the kind of mob is its sixth field, the npc id. On Retail one slot can come from several corpses (area loot): the function returns pairs of GUID and quantity, and the count is split by them.
- **Its name.** The game gives no name for an npc id, so Coffer learns names:
  - at loot time, from `target`, `mouseover` and `softinteract` when that unit's GUID is the slot's source;
  - and, during play, from the target and the mouseover whenever they're creatures (PLAYER_TARGET_CHANGED, UPDATE_MOUSEOVER_UNIT), kept for the session by npc id.
  - A name is saved by npc id (`db.mobs[npcID] = name`) once that mob drops something. A mob whose name was never seen shows as "Unknown mob" until one is.
  - Secret values (Retail) read as nil through `ask`, so a hidden GUID or name records nothing rather than failing.
- **Where.** The zone as the Board already counts it (`E.Zone()`, instances by name), and the area: `GetSubZoneText()`, empty when there's none.
- **When it counts.** When the item reaches the bags from that loot window (`Bags.Pickup` with `lootFor`), only for origin `mob`, not an estimate. The count is the number of items, not kills.

## Saved shape

`db.drops[itemID][npcID] = { n = items, t = last epoch, w = { ["<zone>:<area>"] = items } }`, plus `db.mobs[npcID] = name`. Both created at load like the other lists.

- At most 10 mobs per item: past that, the one with the fewest items goes, the oldest on a tie.
- At most 5 places per mob per item, cut the same way.

## Showing it

- **Earned item hover** (`UI.ItemTip`), after the existing lines, when the item has drop records:
  - `Dropped for you by:` (gold, like "One craft used:")
  - up to 3 lines, most items first: `  Defias Pillager ×12 · Westfall, The Molsen Farm` (the place with the most of that mob's drops; just the zone when the area is empty)
  - then `  and N more` when there are more mobs.
- **Log sale hover:** "Picked up in … , in Westfall" gains ", from Defias Pillager".
  - The tally entry keeps the npc id (`m`).
  - Pickups merge into one entry as today. When a merge joins different mobs, `m` becomes `false` (mixed), so tally entries don't multiply.
  - A sale record copies `m` like `z`, and the hover names the mob only when it's a number.
- The probe's loot line adds the npc id and name.

## Edge cases to test

- A corpse looted without targeting or mousing over it: recorded as its npc id. The name fills in once that kind of mob is targeted or moused over.
- Area loot from several corpses of different kinds, in one slot.
- A secret or unreadable GUID: the item still counts as a mob drop, with no drop record.
- Two pickups of the same item from different mobs merge into one tally entry marked mixed. A sale of it names no mob.
- The caps: an 11th mob and a 6th place push out the smallest.
- An old save with no `drops` or `mobs` loads and creates them.

## Left to the builder

- The exact module split: a new `Drops.lua` for the record and its caps fits the code's pure-module pattern.
- Text colours, and how "Unknown mob" is styled.
