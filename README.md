# PoB Compare

An in-game overlay for **Path of Exile 2** that answers two questions about the item under your cursor:

- **F2: is it an upgrade?** Compares the item against your [Path of Building](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2) build using PoB's own calculation engine: DPS of every skill (minion skills too), Life / ES / Spirit / Mana, resistances after equipping, attributes, requirements you can't meet, and PoB's list of other changes. Rings show both ring slots side by side.
- **F4: what should I buy?** Opens a trade-site search for items that beat what you wear in that slot: a weighted sum of the stats your build wants (resistances you are short on, life, attack damage for attack builds) with the minimum set to your equipped item's score, cheapest first. Hover a piece of gear for that slot, or press it anywhere for a list of searches for every gear slot.
- **F3: what is it worth?** Price check through the official trade site: a suggested price, the 10 cheapest similar listings in your league, editable search filters (tick mods, set minimums, base type, item level, defences) and a link to the same search on the trade site.

It runs PoB's real engine in the background, so the numbers match PoB exactly and stay current whenever PoB updates. It never changes your builds, your PoB install or the game.

## Install

Needs Windows 10/11, [AutoHotkey v2](https://www.autohotkey.com) and Path of Building Community (PoE2), installed normally. The game must run in *Windowed Fullscreen* or *Windowed*.

1. Download the latest zip from [Releases](https://github.com/actualraptor/pob-compare/releases) and extract it somewhere with a plain path, e.g. `Documents\PoB Compare`.
2. Double-click `PoBCompare.ahk`. It finds PoB and your builds folder by itself.

Windows SmartScreen may warn about `engine\pobengine.exe` because it's a small unsigned program. Its full source is `host/pobengine.c`, and you can rebuild it with `host/build.sh`.

## Keys

| Key | What it does |
|---|---|
| F2 | Compare the hovered item with your build. Stays open until you click ×; drag it anywhere. |
| F3 | Price check the hovered item. Tick/edit the filters and press *Search again*. |
| F4 | Trade search for items better than yours: hover gear to open that slot's search in your browser, or press it elsewhere for a list of all slots. Be logged in on the trade site (weighted searches are too big for logged-out use). |
| Ctrl+F2 | Choose the build to compare against, or *Auto* (the character you're playing, matched from the game log). |
| Ctrl+Shift+F2 | Compare item text already on the clipboard (trade site, Discord). |

Keys, league and other options are in `settings.ini` (tray menu → *Edit settings.ini*, then *Reload*).

## Keeping PoB current

PoB can only re-import a character with your Path of Exile login, so the overlay doesn't do it. Instead it reads the game's `logs\Client.txt` to see your character's real level and warns you when the PoB build is behind. Re-import in PoB (Import tab) and press Ctrl+S; the overlay reloads the build by itself.

## How it works

```
PoBCompare.ahk  ── hotkeys, Ctrl+C of the hovered item, overlay window, build picker
      │  files in %TEMP%\PoBCompare (req.txt → resp.txt, written by rename)
engine\pobengine.exe  ── tiny launcher: loads PoB's own lua51.dll (PoB's LuaJIT understands
      │                    its extra syntax: +=, continue, ?.) and runs server.lua
engine\server.lua      ── request loop, build loading/reloading, build list + game-log freshness
engine\HeadlessWrapper.lua ── stubs PoB's graphics API so its engine runs without a window
engine\compare.lua     ── item vs build through PoB's calculator (every skill, every slot)
engine\view.lua        ── turns results into display lines
engine\price.lua       ── trade search/fetch with PoB's "Buy similar" mod matching and PoB's
                          rate limiter; HTTP through Windows' built-in curl.exe
```

### Price checks and GGG's rate limits

The price check talks to `pathofexile.com/api/trade2` the same way the trade website and Exiled Exchange do; no login is needed. Every response's `X-Rate-Limit-*` headers feed PoB's `TradeQueryRateLimiter`, which keeps one request of headroom and refuses locally ("Try again in N s") rather than ever going over the limit.

### Fixes on top of PoB 0.25

- A sceptre swapped into the main hand no longer unequips your focus/shield in the comparison (sceptres are missing from PoB's one-handed weapon table).
- Sceptres aren't offered for the off-hand unless the main hand holds a one-handed martial weapon (PoE2 1.0 rule).
- Attribute requirements are taken from the game's copied text and checked with that slot empty.

## Development and tests

The engine is tested on Linux with a stock LuaJIT, using `tests/transpile.py` to turn PoB's fork-only syntax into standard Lua (only for tests; on Windows PoB's own `lua51.dll` runs it unchanged).

```sh
pip install lupa ziglang
python3 tests/transpile.py <copy of PoB folder>          # test copy only
ENGINE=$PWD/engine WRAPPER=$PWD/engine/HeadlessWrapper.lua BUILDXML=<build.xml> \
  python3 tests/run.py <copy of PoB folder> tests/roundtrip.lua   # every equipped item → "no change"
python3 tests/mock_trade.py   # fake trade API with GGG-style rate-limit headers on 127.0.0.1:8765
```

`roundtrip.lua` feeds each equipped item back into the comparison and expects zero change; `compare_items.lua` runs the sample items in `tests/items`.

## Credits and legal

- Calculations: [Path of Building Community (PoE2)](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2) (MIT). PoB is not included here; the overlay uses your installed copy.
- Not affiliated with or endorsed by Grinding Gear Games. Path of Exile is a trademark of Grinding Gear Games.
- One key press sends one Ctrl+C to copy the hovered item, the same as price-check tools.

MIT licensed, see `LICENSE`.
