# Changelog

All notable changes to PoB Compare. Versions follow [semantic versioning](https://semver.org): a new
feature bumps the middle number, a fix bumps the last one.

## [1.2.1] - 2026-12-22

### Price check (F3)
- Fixed "Unknown item base type" for items Path of Building doesn't know, like magic Tablets:
  the base type is now read from the trade site's own item list ("Elevated Irradiated Tablet of the
  Devoted" searches as an Irradiated Tablet), and the item's mods are matched against the trade site's
  stat list, so they show up as tick boxes like on gear.
- Magic tablets are compared against magic tablets with the same mods and no extra ones by default
  (rare tablets with four mods sell for different prices). Untick "Same rarity, no mods beyond the
  ticked ones" to compare against every rarity.
- Tablet mods are now always recognised: the stat list comes from Path of Building's own copy of the
  trade site's stats (no download needed), and plural forms like "Map contains 2 additional Rare Chests"
  match "Map contains an additional Rare Chest". Items with only 1-2 mods require all of them.
- Mod lines copied with roll ranges ("32(30-40)%") are now read correctly for these items.
- Prices now come from **instant buyout** listings by default. Ordinary listings are full of 1 exalt
  placeholder prices from sellers who never answer, which made many items (like Temple Tablets) look
  worthless. If nothing is listed for instant buyout, it falls back to all listings. Set
  `status=available` under `[trade]` in settings.ini to go back to the old behaviour.
- Normal (plain) map items like a Temple Tablet are compared against normal ones only.

## [1.2.0] - 2026-12-22

### Price check (F3)
- New tick box "Crafting base: same rarity, no mods beyond the ticked ones": finds only items of the
  same rarity (magic with magic, rare with rare) that have no more mods than the ones you ticked, so a
  magic or rare item with a few great mods and open slots is priced against other crafting bases, not
  against finished rares. Off by default; works for magic and rare items.
- Also includes the 1.1.0 changes below (1.1.0 was never released as a download).

## [1.1.0] - 2026-12-15

### Price check (F3)
- New tick box "Level requirement at most": only finds items with the same or a lower level
  requirement (low-level items with good rolls are worth more). Off by default, pre-filled with the
  item's own requirement from the game text; works for rares, magic items and uniques.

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
