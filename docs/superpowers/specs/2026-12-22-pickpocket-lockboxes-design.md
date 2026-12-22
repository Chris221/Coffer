# Coffer: Pickpocketing and Lockboxes as their own activities

## Why

Pickpocketed gold and items are filed under Mob drops, and what comes out of a lockbox under Chests &
containers. A rogue can't see what either earns, and a saved file can't show whether Coffer files them
correctly, because it only holds the result.

## Goals

- **Pickpocketing**: gold and items from a Pick Pocket loot window.
- **Lockboxes**: gold and items from a locked box in your bags, whoever unlocked it, and from a locked chest
  in the world that you opened with Pick Lock. A junkbox is itself pickpocket loot; what is inside it is
  Lockboxes.
- Both work like the other activities: rows, icon, color, sales credited back to them, the Log (filter and
  "file under"), all ten languages.
- The saved file shows why a window was filed as it was, for the cases that can go wrong.

## Non-goals

- Changing what is already recorded. Old entries stay; the Log can move them by hand.
- Lines of their own on the Board. An older Coffer refuses a whole shared update that holds an activity it doesn't
  know, so a new code would hide the player from everyone who hasn't updated.
- Pickpocket chances per mob in the Drops data. Pickpocketing still never counts as a mob drop or a kill.
- Lockpicking skill, or tips for unlocking other players' boxes (tips arrive by trade and stay there).

## Approaches

- **Two new origins, decided at the loot window (chosen).** The same mechanism skinning uses. Everything built
  on origins (tally, sales, Log, sessions) follows by itself.
- **Keep the origins, add a tag to the entry.** Old versions would read the data unchanged, but every screen
  would need to know about tags, and a sale would not carry it.
- **Work it out later from the item** (junkboxes and the like). No new detection, but pickpocketed coin and
  ordinary items can't be told from a kill.

## Design

**Origin keys:** `pickpocket` and `lockbox`. Labels "Pickpocketing" and "Lockboxes".

**Pickpocketing.** A loot window is a pickpocket when Pick Pocket (spell 921) was cast at most 2 seconds before,
or, for a rogue, its source is a creature that is still alive. That is today's `pocketed` test, with these changes:

- One cast claims one window. A corpse looted right after a pickpocket is a mob drop, and so is any creature the
  client says is dead.
- The last Pick Pocket counts even when another cast followed it, as in a macro.
- When the client says which mobs the cast can have been on (target, mouseover), a window from another mob isn't it.
- A living source without the cast is a pickpocket only for a rogue, and not right after an Opening cast. For anyone else it stays a mob drop that the
  Drops data doesn't count, as today.
- It is decided before the window's coin origin is set (`state.lootOrigin` in `handleLoot`), for the whole
  window. Decided per slot afterwards, the items would move and the coin would stay in Mob drops.

**Lockboxes from the bags.** The item used is known when the box is opened (`hooks.UseContainerItem`), so it is
kept with `openedAt`. If it is a lockbox, the loot is `lockbox`. Loot reaches Coffer two ways, the loot window
(`handleLoot`) and the bag change with no window seen (`Bags.lua`, step 2), and both must ask the same function.
Any other opened item stays `container`. A box counts for one window, within 2 seconds of the click.

**What a lockbox is.** A fixed list of item IDs: every item whose lock Lockpicking can open, read from the game's
own item and lock tables. When a box is opened it is already unlocked, perhaps an hour earlier or by someone
else, so the Pick Lock cast can't tell. On WoW Forever 1.60.1 and Classic Era 1.15.9 the tables give the same 27
items, among them 4632 to 4634, 4636 to 4638, 5758 to 5760 and the junkboxes 16882 to 16885. One list of 52 covers
all five clients (two test items left out), with the builds it was read from in a comment.

**Locked chests in the world.** `lockbox` when Pick Lock (spell 1804, or its localized name) was the cast that
opened the window and the source is a game object, or one the client hides. Pick Lock shares the kind `open` with the ordinary "Opening"
today; it gets its own kind. An ordinary chest stays `container`.

**Why it was filed so.** `CofferDB.picks`, always on, the newest 200, no names of anyone. One entry per loot
window that follows a Pick Pocket or Pick Lock cast by at most 10 seconds, has a living creature as its source, or
comes from an opened lockbox: time, source kind, last cast's spell ID and age, opened item ID, whether the
creature was alive, number of slots, and the origin chosen. The 10 seconds are wider than the 2 that decide, so a
window the rule just missed is there to see.

**Places that list activities:** `Craft.FREE` (both are free materials), `Log.ACTIVITIES` (after `mob`),
`Labels` (origins, `Labels.Origin`, icons, colors) and `Locale.lua`. Not `Farm.ORDER` or `Share.CODES`. An older
version that meets the new keys shows the key itself as the label, which is acceptable.

**On the Board.** Pickpocketing counts as Mob drops, time and gold, on the player's own Board and in what is shared.
It happens on the same run as the kills: leaving its gold out while its minutes sit between two kills would make a
rogue's rate too low. Everywhere else it is Pickpocketing. Lockboxes are not on the Board, like other containers.

## Not yet seen in game

Both spell IDs firing on Forever, and the source kind the client reports for an opened box. `picks` answers both
from the first rogue who plays with it. Neither can make things worse than today: an unrecognized case is filed
where it is now.

## Tests

Each of these fails on today's code or guards a rule above:

- Pickpocketed coin and items are `pickpocket`; selling the item later credits Pickpocketing.
- A corpse looted 1 second after a pickpocketed window is `mob`, and its kill counts.
- Pick Pocket with an unreadable source is still `pickpocket`.
- A lockbox opened long after it was picked, and one never picked by this player, are `lockbox`, through the loot
  window and through the bag change alone. A clam is `container` both ways.
- A chest opened with Pick Lock is `lockbox`; one opened normally is `container`.
- A junkbox taken by pickpocket is `pickpocket`, its contents `lockbox`.
- The Board's shared text holds neither key.
- `picks` keeps 200, includes a window 5 seconds after Pick Pocket, and holds no strings but the two origin and
  source words.
- Every language has both labels (the existing test covers it once the labels are added).
