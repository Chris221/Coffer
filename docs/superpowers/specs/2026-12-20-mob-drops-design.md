# Mob drops: which mob, where, and how often

Approved approach: a drop record per item (option 1 below). Shown in Coffer's window only. Drop rate added at Chris's request after the first approval ("Could it also know the drop rate, like the rate we see it at").

## Why

When an item from mob drops sells well, Chris wants to know which mob dropped it, where, and how often it drops for him, so he can go back and farm it again. Coffer already knows the corpse each looted item came from (the loot window gives its id) and the zone it was looted in (kept for the Board since PR 1). It doesn't keep which kind of mob it was, the area within the zone, or how many corpses of that mob were looted.

## Goals

- For every mob corpse looted from now on: the kind of mob and its name, and a count of corpses of that kind looted.
- For every item seen on a mob corpse: how many corpses of that mob had it (the rate is that out of the corpses looted), how many items, the zone and the area within the zone (the minimap's subzone text, such as "The Molsen Farm").
- Hovering an item on the Earned tab shows which mobs it drops from, with your drop rate and where, most drops first.
- The Log's sale hover names the mob when every item in that sale came from one kind of mob.

## Not doing

- The game's own item tooltip (bags, auction house, chat links). Coffer's window only.
- Skinning, herbs, ore, fishing, chests and pickpocketing. Mob drops only (loot whose origin is `mob`).
- Loot from before the update: it never recorded the mob.
- Sharing it: drop records never go on the Board or over addon messages.
- Following the range and character buttons. The hover is your whole history across all characters.
- Counting kills. The rate is out of corpses you looted (see below).

## Approaches considered

1. **A drop record per item (chosen).** A small table, item → mobs, filled at the loot window. The Earned hover reads it whatever range or character is picked. The mob also rides on the item's tally entry to its sale, like the zone does, for the Log. Cost: the hover doesn't follow the range buttons, which doesn't matter for "where do I farm this".
2. **Follow the range buttons.** Put the mob into the Earned buckets' item totals. Changes the totals every tab reads, for no gain in "where to farm".
3. **The Log only.** Smallest. You'd have to read sale by sale.

For the rate, out of what:

- **Corpses you looted (chosen).** Read from the loot window, which every client has. A corpse with nothing on it can't be opened, so it isn't counted: the rate is a little high for mobs that often have nothing. This is the rate you see in your own loot windows.
- **Kills.** From the combat log. Rejected: Retail no longer lets addons read it, and in a group it counts kills you never looted.

## What is recorded

All of it at the loot window (`handleLoot` in Events.lua), for slots whose origin is `mob`, except pickpocketing. A loot window counts as pickpocketing when Pick Pocket (spell 921) was cast in the last 2 seconds, or when the mob it came from is still alive (`UnitIsDead` reads false for the target, mouseover or soft-interact unit with that GUID). A pickpocketed mob's corpse, looted later, still counts.

- **The mob.** A loot slot's source is a GUID (`GetLootSourceInfo`). For a `Creature-…` GUID, the kind of mob is its sixth field, the npc id. On Retail one slot can come from several corpses (area loot): the function returns pairs of GUID and quantity, read all of them.
- **A corpse looted.** Each corpse GUID counts once toward its mob's corpses (`db.mobs[npcID].n`), the first time a loot window shows it. Closing and reopening the window on the same corpse, or skinning it after, doesn't count it again: Coffer remembers this session's corpse GUIDs (the last 200), and which items it has already counted on each.
- **An item on a corpse.** Each item counts once per corpse: one more corpse that had it, plus its quantity in items. It counts when the item shows in the window, whether or not you take it or win its roll, because it dropped. A coin slot counts toward the corpse but is no item.
- **Its name.** The game gives no name for an npc id, so Coffer learns names:
  - at loot time, from `target`, `mouseover` and `softinteract` when that unit's GUID is a slot's source;
  - and, during play, from the target and the mouseover whenever they're creatures (PLAYER_TARGET_CHANGED, UPDATE_MOUSEOVER_UNIT), kept for the session by npc id.
  - A name is saved with the mob (`db.mobs[npcID].name`) once one of its corpses is looted. A mob whose name was never seen shows as "Unknown mob" until one is.
  - Secret values (Retail) read as nil through `ask`, so a hidden GUID or name records nothing rather than failing.
- **Where.** The zone as the Board already counts it (`E.Zone()`, instances by name), and the area: `GetSubZoneText()`, empty when there's none.
- **For the Log.** The loot window's pending entry for the item (`state.pendingLoot`) keeps the npc id when every corpse it came from is one kind of mob, so `Bags.Pickup` can put it on the tally entry.

## Saved shape

- `db.mobs[npcID] = { name = "Defias Pillager", n = corpses looted }`. One small entry per kind of mob ever looted, no cap.
- `db.drops[itemID][npcID] = { k = corpses that had it, n = items, t = last epoch, w = { ["<zone>:<area>"] = { k = corpses, t = last epoch } } }`.
- Both created at load like the other lists.
- Caps:
  - At most 10 mobs per item, and at most 5 places per mob per item.
  - When a new one must go in, the one with the fewest corpses goes, but only among those last seen more than an hour before. If every one was seen within the hour, the oldest goes.
  - Why the hour: a new mob or place always starts at one corpse. With a plain "fewest goes" rule, two new mobs farmed together on a full item (cloth, say) would push each other out forever and never count. Found in the final review, changed then.
  - A mob cut from an item and seen again starts that item's count over, so its rate reads low until it builds up again.

## Showing it

- **Earned item hover** (`UI.ItemTip`), after the existing lines, when the item has drop records:
  - `Drops from:` (gold, like "One craft used:")
  - up to 3 lines, most corpses first:
    `  Defias Pillager 15% (12 of 80) · Westfall, The Molsen Farm`
  - The percentage is `k` of the mob's `n`. It has one decimal under 10% (`0.4%`), and is whole from 10% up.
  - The place is the one with the most of that mob's corpses. Just the zone when the area is empty.
  - then `  and N more` when there are more mobs.
- **Log sale hover:** "Picked up in … , in Westfall" gains ", from Defias Pillager".
  - The tally entry keeps the npc id (`m`).
  - Pickups merge into one entry as today. When a merge joins different mobs, `m` becomes `false` (mixed), so tally entries don't multiply.
  - A sale record copies `m` like `z`, and the hover names the mob only when it's a number.
- The probe's loot line adds the npc id and name.

## Edge cases to test

- A corpse looted without targeting or mousing over it: recorded under its npc id. The name fills in once that kind of mob is targeted or moused over.
- The loot window closed and reopened on the same corpse (bags full): the corpse and its items count once.
- Skinning a corpse after looting it: not counted again, and the skinning loot is no drop.
- Area loot from several corpses of different kinds, in one slot: each corpse counts for its own mob.
- An item lost on a roll still counts as dropped.
- A secret or unreadable GUID: the item still counts as a mob drop for gold, with no drop record and no corpse.
- Two pickups of the same item from different mobs merge into one tally entry marked mixed. A sale of it names no mob.
- The caps: an 11th mob and a 6th place push out the smallest of those not seen in the last hour. Two new mobs farmed together on a full item both keep counting.
- Pickpocketing a mob records nothing, and its corpse still counts when looted later.
- An old save with no `drops` or `mobs` loads and creates them.

## Left to the builder

- The exact module split: a new `Drops.lua` for the record, its caps and the hover lines fits the code's pure-module pattern.
- Text colours, and how "Unknown mob" is styled.
