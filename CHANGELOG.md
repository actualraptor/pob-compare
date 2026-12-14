# Changelog

All notable changes to PoB Compare. Versions follow [semantic versioning](https://semver.org): a new
feature bumps the middle number, a fix bumps the last one.

## [1.1.0] - 2026-12-14

### Upgrade finder (F4)
- Hover a helmet, body armour, gloves, boots, amulet, ring or belt and press F4 to search just that slot; press it
  anywhere else to search every gear slot, one at a time.
- Searches stay within the trade site's logged-out complexity limit (at most 9 weighted stats; fewer and a retry
  if the site still says the query is too complex).
- Each search is a weighted sum built from your build: resistances you are short on weigh most (all-res counts for
  all three), then life (or energy shield for ES builds), chaos resistance, and for attack builds flat attack
  damage, attack speed, accuracy and melee skill levels where those roll. Only items you can wear (level and
  attributes) within your price cap.
- The 10 best matches per slot are run through PoB; the 3 best real upgrades are shown with price, resistance and
  life change and DPS change. Rings are tried in both ring slots.
- "Copy whisper to clipboard" for each find, and a link to the full search on the trade site.
- Settings: `[keys] upgrades`, `[upgrades] max_price`, `[upgrades] currency`.

## [1.0.0] - 2026-12-13

First release.

### Compare (F2)
- Compares the hovered item with your Path of Building build using PoB's own calculation engine
  (runs PoB's `lua51.dll` headless, so numbers match PoB and follow PoB updates).
- DPS for every skill in the build, minion skills included, not just the main skill.
- Life, Energy Shield, Spirit, Mana, Armour, Evasion, resistances after equipping (cap and uncapped
  shown), attributes, plus PoB's own list of other changes.
- Ring 1 and Ring 2 (and every valid slot) compared side by side; jewels show the best 3 sockets.
- Requirement check from the game's copied text (level, Str, Dex, Int), measured with the slot empty.
- Window stays open until you click ×, can be dragged, never takes focus from the game.

### Price check (F3)
- Searches the official PoE2 trade site: suggested price (3rd cheapest listing), the 10 cheapest
  similar listings with item level and listing age, and a link to the same search on the trade site.
- Rares: all-but-one mods at 85%+ of your rolls, one automatic retry if nothing is listed.
  Uniques by name, currency/gems/other items by name.
- Editable filters like Exiled Exchange: tick mods, edit minimums, same base, item level, defences,
  then Search again.
- Uses PoB's trade rate limiter fed by GGG's rate-limit headers; refuses locally instead of going over.

### Builds and freshness
- Ctrl+F2 build picker, including Auto (matches the character you're playing from the game log).
- Reads the game's Client.txt and warns when the PoB build's level is behind your character.
- Reloads the build automatically after you save it in PoB.

### Fixes on top of PoB 0.25
- Sceptre in the main hand no longer unequips the off-hand in comparisons.
- Sceptres only offered for the off-hand with a one-handed martial weapon in the main hand.
