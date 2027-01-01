# Coffer

## Changes
### Changes in 1.4.0
- Earned and Spent share one tab, Summary: what you earned, then what you spent, each with its own total, bars and shares. Click either title to hide its list; Coffer remembers it
- Hover Cash net to see how it is worked out, and why Earned minus Spent can come out lower. Cash in stands out in the line under the cards
- Hover an activity to see where its gold came from, one line each with the amounts lined up, and what is still unsold. It used to be one long sentence
- Mob drops has an orange bar. It was red, which now only means spending

### Changes in 1.3.1
- Gold you loot, or get for a sale, in the first seconds after a quest turn-in counts under what it came from. It used to count as quest gold, even once the quest's own reward had arrived
- Something you buy from a vendor right after a quest turn-in is saved as bought, with what it cost. It used to count as a quest item that cost nothing, so selling it later showed too much profit
- Gold from a lockbox you open with the mailbox or the Auction House open counts under Lockboxes. It used to count as mail or other income, or in a group as Mob drops, also on the Board
- Pick Pocket from a mouseover macro counts under Pickpocketing even if your mouse has moved to another mob by the time it lands. It could count as a mob drop and add a kill
- What is already recorded stays where it is; click an entry in the Log to move it

### Changes in 1.3.0
- The Board can rank your characters by All farming: herbing, mining, skinning, fishing and mob drops together, with time spent on two at once counted once. The Board opens on it until you pick an activity. It lists only your own characters for now; pick another activity to see other players. Farming from before this version counts too, but its overlaps weren't saved, so a rate can read low, down to about half if you skinned what you killed, until those days drop out after 30 days
- What a quest costs has its own category in Spent, Quest costs, with the quest's name: the 3 silver Gnomeregan's Sparklematic 5200 takes per wash, for example. It used to count as Other
- Bank slots and tabs you buy have their own category in Spent. They used to count as Other
- An item a quest hands you as you accept it counts under Quests. It used to show as Already owned
- A repair or purchase just after a quest turn-in no longer counts as Other
- What is already recorded stays where it is; click an entry in the Log to move it

### Changes in 1.2.0
- Pickpocketing and Lockboxes are activities of their own. What you pickpocket used to count as Mob drops, and what comes out of a lockbox, a junkbox or a chest opened with Pick Lock as Chests & containers. What is already recorded stays where it is; click an entry in the Log to move it
- On the Board, and in what you share, pickpocketing still counts as Mob drops: it is part of the same run
- What you get from disenchanting, prospecting and milling counts under Crafted and carries what the item you broke down cost. It used to count as Chests & containers, with its whole sale as profit. What is already recorded stays where it is; click an entry in the Log to move it
- An item that reaches your bags long after its loot window, such as one won on a group roll, now counts under what it dropped from instead of Already owned. So does an item you win on a roll from a corpse someone else opened, on game versions that show roll results. Items already recorded stay as they are
- Items under Already owned say when you picked them up, or that Coffer never saw them arrive. Hover one to see the session
- On WoW Forever, gold and items you mail or trade between your own characters are recognised as yours: the gold is a transfer, and items mailed to another of your characters keep where they came from. Surnames used to hide them, so the gold counted as spent and earned and the items as Mail
- Buying an item back from a vendor undoes its sale. The item keeps where it came from and what it cost, where it used to come back as Already owned with the sale still counted
- A repair charged at the same moment as your sales, as addons that sell and repair for you do it, shows at its full cost and the items at their full price. It used to come off the items' price, sometimes with no repair shown at all
- On WoW Forever, mobs you loot in a dungeon get their names once you are back outside, where the game no longer hides them. They used to stay Unknown mob; those already recorded get their names too
- Quest gold that arrives a moment before the game says the quest was turned in now counts under Quests. It used to land in Other income, or in Mob drops while in a group
- Training costs name the right skills when you buy several in a row
- The Log starts a new line of looted coin when you change zones, so each line names the zone its coin came from
- If you use the Snag Companion app, you can choose there to share Coffer's saved data to help fix bugs that show no error. It is off until you turn it on, and other players' names are never sent. The README's Privacy section says what is

### Changes in 1.1.0
- Coffer now reads in German, French, Spanish, Portuguese, Italian, Russian, Korean and Chinese (Simplified and Traditional)
- A one-time note asks players on those languages to report wording with `/coffer bug`
- Auction House mail is recognised on game languages other than English
- Dates and coin letters follow the game's language
- The window's tabs now sit along its bottom edge, and a Back button returns from a past session
- A Log tab lists every gold change of the last 30 days (looted coin from one run of kills is one line). Click an entry to file it under the right activity or category; a sale takes the rest of its batch with it, the same item from the same pickup, held or already sold, and picking Coffer's choice again puts it back
- An AH Sales tab lists what you sold on the auction house, one line per item: units, average price, the range of prices and profit each where known, and each sale's date and price a click away. Sort it by gold or by newest sale
- A Wealth tab graphs your gold over time, one bar per hour, date or week: your characters' gold with the warband bank on top where the game reports it, and the change over the range
- A Records tab: your best session, day, reset week and gold per hour, your most gold and biggest auction sale, and streaks of profitable days and reset weeks. Click a record to open its session, date or week, or the Wealth or AH Sales tab
- A Board tab ranks your characters by gold per hour for herbing, mining, skinning, fishing and mob drops over the last 30 days, with the zone each does it best in. Coffer now times each of those activities by zone and credits what their loot sells for back to when it was picked up
- The Board tab can share: turn sharing on and your guild and friends who use Coffer see your characters' rates (never your gold or your alts' names), and you see theirs. Boxes in settings choose who gets them: your guild, your friends, your Battle.net friends. Right-click a player to hide them. /coffer board check, echo and fake test it alone
- History lists its sessions in columns: start, length, earned, cash net and gold per hour
- A sale counts in the session you sell it in, under the activity the items came from and with its profit over what they cost. It used to count in the session where you picked the items up, so selling yesterday's crafts showed only in Cash net. When you first load this version, the sales still in the log (the last 30 days) move to the session they were sold in, with their cost and profit; older ones stay where they were
- A bought or crafted item's cost is no longer rounded down per item: 5 water bought for 23c and sold back for 5c now show 18c lost, not 15c. A stack sold in several goes can still be a copper off
- A settings page under Options → AddOns → Coffer (also `/coffer settings`, the gear on the window, or right-click the minimap button): show or hide the minimap button, the thousands separator for gold (the game's own by default, or none, comma, period, space or apostrophe), a 12-hour clock, realm time instead of your computer's, delete a renamed or deleted character's data, reset the window
- The window can be resized from its bottom-right corner
- Report a problem from the window or with `/coffer bug`: Snag makes a report with Coffer's recent activity to paste at bugs.chrissiena.com. Retail, Mists, Classic Era and TBC Anniversary are new, so please report anything odd there
- Works on Retail, Mists of Pandaria Classic, Classic Era (with Hardcore and Season of Discovery) and Burning Crusade Anniversary, as well as WoW Forever
- Gold moved to or from the warband bank or guild bank is a transfer, not spending or income
- Classic Era and TBC Anniversary: auction listings, deposits and sales are tracked like on the other clients
- New icon, a gold chest on an emerald disc, now on the minimap button too
- Gathering (herbing, mining, skinning, fishing, opening) is recognised in every game language, and on clients whose gathering spell IDs Coffer does not list
- Transmog, barber and reforging spending get their own lines under Spent; Black Market spending lands in AH purchases
- WoW Token purchases (Spent) and sales (Other income); crafting-order fees (Spent), refunds (Other income) and commissions (Earned, under Crafted)
- Items moved through the warband bank keep the activity and session they came from
- Items you carry are no longer counted again as new loot when your bags are slow to load after a loading screen
- Crafting profit: a crafted item carries the cost of what went into it, through chains (Wool Cloth into Bolt of Woolen Cloth into boots). Selling it credits Crafted with the profit, like Flipping, and its line reads "each: sold 22s 01c · cost 17s 36c · profit +4s 65c"; hover it for every price it sold for and what one craft used. Bought materials cost what you paid, drops and gathered ones nothing, anything else its auction price (marked ~)
- Spent expands: click a category to see what you bought and at what price (vendor and AH items), the skills you trained, where you flew, who you mailed and what you posted
- Vendor purchases stay on the right item when you buy quickly: two clicks the game charges at once, or an item picked up and put back, no longer move the count to another item, and a bulk buy counts every unit when a reputation discount makes it cheaper than the listed price
- Auction purchases record the item at the buy, so bought items carry their price whether they come to your bags or by mail
- Posting several auctions at once no longer files the extra deposits as AH purchases, and an auction you cancel comes back keeping its activity
- Coffer now remembers which mob each item drops from, where, and how often (out of the corpses of that mob you looted). Hover the item on the Earned tab to see it. The Log's sale hover names the mob

### Changes in 1.0.0
- First release, for WoW Forever (Interface 16001)
- Shows what earned your gold, grouped by activity (herbing, mining, mob drops, quests, looted coin, flipping, and Other income for gold from other players and refunds), with the channel it came in by (AH, vendor) and the items behind it
- Shows what you spent, grouped by category (repairs, vendor and AH purchases, deposits, postage, flights, training)
- A meter-style window: cards for earned, spent, net and gold per hour, then Earned, Spent and History tabs with a coloured bar, icon and share per activity; Session, Today, Week and All time views, for this character or all characters, and a list of past sessions
- Sales are credited to the session where the items were picked up, so a session's earnings keep growing as its items sell later
- "(est.)" and "(some est.)" mark activities Coffer had to guess from the item's type, one row per activity
- Gear you bought, wore and then sold shows as "Gear resold" at the full price (the purchase is already under Spent); it is left out of gold per hour. Coffer follows equipped items, so gear you put on keeps where it came from
- Mail and trades between your own characters count as transfers, not income; `/coffer alt add|remove|list` manages alts (a name without a realm means your current realm)
- A minimap button (drag it around the minimap; `/coffer minimap` hides or shows it) whose tooltip shows this session's earned, net, gold per hour and best activity; it also shows up in broker displays such as Titan Panel
- With an auction addon installed (optional: GoldCap, Auctionator, TradeSkillMaster or Auctioneer), loot you still hold is valued at its auction prices ("6 unsold ~1g 20s"), kept apart from real gold
- Leaving the mailbox is noticed even when the game does not announce it, so later auction deposits, training and flights never count as postage
- Collecting several auction sales at once (Open All) credits every sale to its own activity
- Your share of coins a party member loots counts as mob drops, so gold per hour in a group is right
- Loot windows the game opens before their contents are ready are read once they are
- The "A buyer has been found for your auction of X" line ends with the price you listed it at, e.g. "(listed at 42s each)", or the range when several listings of that item had different prices
- Its own coffer icon in the addon list
- Everything stays local in the `CofferDB` saved variable
