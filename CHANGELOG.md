# Coffer

## Changes
### Changes in 0.1.0
- First release, for WoW Forever (Interface 16001)
- Shows where your gold came from, grouped by activity (herbing, mob drops, quests, vendor and auction house sales), and where it went, grouped by spending category
- Session, Today, Week and All time views, for this character or all characters, with gold per hour and a list of past sessions
- Two numbers per session: cash in, and what that session's pickups earned, which keeps growing as they sell later
- Rows that had to be guessed are marked "(estimated)"
- Mail and trades between your own characters count as transfers, not income; `/coffer alt add|remove|list` manages alts
- Everything stays local in the `CofferDB` saved variable
