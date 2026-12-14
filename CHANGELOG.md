# Changelog

All notable changes to PoB Compare. Versions follow [semantic versioning](https://semver.org): a new
feature bumps the middle number, a fix bumps the last one.

## [1.1.0] - 2026-12-14

### Upgrade searches (F4)
- Hover a helmet, body armour, gloves, boots, amulet, ring or belt and press F4: your browser opens a trade search
  for items that beat what you wear in that slot. Press F4 anywhere else for a list of searches for every slot.
- The search asks for at least every stat the item has that your build uses: fire, cold and lightning resistance
  (as the trade site's totals, so implicit, explicit and all-res count together), life, and for attack builds flat
  attack damage, attack speed, accuracy and melee skill levels, plus movement speed on boots. Cheapest first,
  only items you can level into. Runes count toward the totals, and armour pieces also ask for at least the
  item's main defence (Armour, Evasion, or Energy Shield for ES builds). Untick or lower any filter on the trade site.
- With nothing hovered, the searches use your equipped items; for rings, the weaker of your two rings.
- Nothing is bought or whispered for you, and the app makes no trade requests for this: the search opens in your
  browser.
- Setting: `[keys] upgrades` (default F4).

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
