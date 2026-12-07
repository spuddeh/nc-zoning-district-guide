# Changelog

All notable changes to NC Zoning District Guide are documented here.
This project uses [semantic versioning](https://semver.org/).

## [Unreleased] - 1.2.0

Requires NC Zoning Board - Core 1.2.0.

### Added

- SHOW ON MAP routes with no map open when Map Waypoint Bug Fixes 1.2.0 or later is installed
  (T187). `WorldActions.SetWaypoint` calls `MappinSystem.TrackMappinByID` after registering or
  moving the marker, when `autoTrackMarker` is on and the slot does not already hold it. The call
  sits behind `@if(ModuleExists("MapWaypointBugFixes.Tracking"))`, a soft dependency: without it
  the map still opens and `MapFocus` tracks the pin there. `NCZDG_FocusMarker` skips
  `TrackMappin` for a pin already tracked. Verified in Testing: slot = marker id and a 52-point
  route, map never opened.

### Fixed

- A load no longer leaves the tracked slot on a marker the save did not keep (T200). Game 2.5
  saves the tracked slot but not an `ApartmentVariant` pin, so the slot came back holding the
  marker's id with no pin behind it (measured, and A/B'd against a `CustomPositionVariant` pin,
  which is kept). `NCZDGWorldActions` now keeps the marker's id, location, title and position in
  persistent fields (strings as `CName`: redscript rejects a persistent `String` with
  `INVALID_PERSISTENT`). `OnPlayerAttach` looks for the pin for 10 s; a pin the save did keep is
  adopted and its caption rewritten, otherwise the slot is untracked when it holds that id and the
  fields are cleared. The waypoint is not recreated after a load. Verified in Testing: slot = 0
  after the load, `[SYNC] the save did not keep marker` in the log.

- Card thumbnails are no longer hidden and re-fetched on every refresh. `BindCard` called
  `SetCardImageState` unconditionally, which clears `slot.image` whether or not the incoming
  location has a picture, and then re-queued the fetch. `QueueImage` dedupes only against entries
  still in `m_pending`, and `OnImagePoll` erases an entry the moment it is applied, so nothing
  stopped the repeat. `Refresh` runs on every search keystroke, every page turn and every district
  click, so typing re-requested every visible thumbnail per character. `NCZDGCardSlot` carries
  `locId` and `thumbUrl`, and both calls are skipped while the slot still holds the same picture.
  A failed fetch is remembered the same way, so the placeholder stays put rather than the card
  asking again.

- `NCZDG_DescCap()` was declared twice in `GuideController.reds`, at 128 and at 140, the later
  declaration winning. The 128 block described a card layout that predates the thumbnail - three
  description lines at ~545 wide - and is gone with it; the rule it carried about deriving a cap
  from a single measured line moved onto the survivor. One declaration remains, at 140, which is
  the value that was already in force, so no card renders differently. `NCZDG_DescCapThumb()` (95)
  went with it - it was declared for a narrower cap on a card carrying a thumbnail, and no call
  site was ever written.

- Every area name on screen is translated. A registry district or subdistrict name is English data,
  and four sites rendered one raw: `NCZDGArea.Label()` (the left nav, and the `{area}` token in the
  status line through it), `NCZDG_AreaName()` (the district-enter banner and the fast-travel arrival
  panel, both through `PanelBuilder`) and both arms of `NCZDG_AreaLabel()`. All four now go through
  `NCZDG_LocalizeArea`, a bridge over Core 1.2.0's `LocalizeArea`. The world map panel needed no
  change: it draws counts, and the district name above it is the game's own widget.
  `district` and `subdistrict` stay English throughout - they are the matching keys, and only what
  reaches a widget is translated. Verified in game in Chinese, on all four surfaces.

- The fast-travel arrival panel is placed in the canvas that already scales. `FastTravelWatcher`
  put it at `(56, 653)` against `Base Window`, which IS the screen at scale 1 - so those are screen
  pixels and they suited one monitor: 45% down at 1440p, 69% down at 1080p, on top of the
  quick-slot HUD. The panel's SIZE was never wrong, only its position.

  It now parents into `BracketsContainer` (`Base Window` > `Root` > `BracketsContainer` on the
  notifications layer), a 3840x2160 canvas whose scale is `screenH/2160` - 0.5 at 1080p, 0.667 at
  1440p - and is positioned in 4K design units at `(84, 1169.5)`. The game does the scaling and the
  positioning, so no resolution appears in the file. The explicit `SetScale` is gone with it:
  applying it inside a canvas that already scales squares it.

  Both constants are the confirmed-good 1440p rendering converted, `56 / 0.667 = 84` and
  `780 / 0.667 = 1169.5`. Measured after: 1440p and 1080p both place the panel at 0.55 of screen
  height, and the fast-travel panel and the district-crossing banner sit at the same height.

  `NCZDG_ChildNamed` walks one level at a time on the index API rather than calling
  `GetWidgetByPathName`, whose separator is undocumented; a wrong separator returns null in silence
  and is indistinguishable from the tree having changed. Not found falls back to the screen-pixel
  placement and warns. Both hosts are named when removing the previous panel, so a panel parented
  to the window before a tree change is still cleaned up after it.

  The banner and the guide popup are unaffected. Both parent into widgets that already carry the
  game's scale, and neither holds a screen pixel.

- The SHOWING filter tooltip named Cyber Engine Tweaks, which stopped being a dependency at 1.1.0.
  Corrected in `GuideController.reds` and `translations/English.reds`, and in the German and
  Russian slots.

### Changed

- **The minimum Core is 1.2.0**, up from 1.1.0. `CoreBridge.reds` imports Core's `NCZoning.Api1_2`
  version marker (guarded on `NCZoning.Api`, like every other Core import), so with an older Core
  RedRequire names the version needed. `LocalizeArea` arrives in that version and `@if`
  cannot soften it: `ModuleExists` tests for a MODULE, not a function, so an older Core compiles
  the guarded arm and then dies on `UNRESOLVED_FN`, taking every redscript mod on the machine with
  it. Stated in the Nexus description and `release-manifest.json`.
- German and Russian cover the 1.1.0 search panel. Both ship as their own downloads under
  `optional-files/`, so neither needs a release here to reach a player.
- **The guide keybind's name is `nczdgOpenGuideKey`**, not `openGuideKey`, in both
  `overridableUI` (`r6/input/nczdg.xml`) and `NCZDG_KeyOpenKey()` (`RCFAdapter.reds`). An
  `overridableUI` name is global across every installed mod, so an unprefixed one shares a binding
  with any other mod declaring it. RCF uses the row key as both the input name and the storage key,
  and `DVRCF_Store.RestoreInto` reads only schema row keys, so a key rebound under the old name is
  not carried over: the player gets `'` once and rebinds. The `NCZDGKeybind.openGuideKey` field
  keeps its name, since `GetInt`/`SetInt` map the row key to it.

## [1.1.0] - 2026-08-07

### Changed

- Install marking and the install filter no longer depend on Cyber Engine Tweaks. Core 1.1.0 detects
  in redscript over `RedFunc.ArchiveExists`, so the capability arrives through the Core and CET
  leaves this mod's requirements. **RedFunctions is not added to them either** - it reaches here
  through the Core, and a requirement list names direct dependencies only.
- The recency badge and the map panel's "N recently updated" count answer from a real clock. No call
  site changed: `NCZLocation.RecentlyUpdated()` is the same method, and the Core recomputes it
  against `RedFunc.RealTimestamp()` at every store swap. A cache read weeks later now answers for
  today rather than for the day it was written.
- `UNKNOWN` gains a second permanent case beside AMM: a location mod shipping only ArchiveXL `.xl`
  files. An `.xl` is a manifest rather than a mounted archive, so no archive query can see one.
  Stated in the README, the Nexus description and the in-game docs page.
- Eight source comments describing the removed CET scan rewritten - `CoreBridge.reds` (the ready
  fallback, the availability gate, the Unknown cases, the deferred `[READY]` line),
  `GuideController.reds` (the filter's visibility gate), `Config.reds` and `MapPanelInject.reds`.

### Added

- Search expressions in the guide: `&`, `|` and `!`, matching **World Builder's grammar term for
  term** (`_source/CP77_entSpawner`, `modules/utils/utils.lua`, `miscUtils.matchSearch`). Flat,
  no precedence, no brackets: the query is scanned left to right, each operator governs the word
  that FOLLOWS it, and the first word is governed by `|`. The answer is
  `(some | word matched) AND (every & word matched) AND (no ! word matched)`.
  `NCZDG_ParseQuery` walks the string character by character - `StrSplit` cannot express it,
  because the operators have to be read in the order they appear. The whole query is tested as a
  plain substring first, which is what keeps a phrase searchable.
  - **One deliberate departure: an exclusion on its own is a search.** `!corpo` lists everything
    except corpo (248 of 295); World Builder returns an empty list, because nothing sets its OR
    flag. `NCZDGQuery.hasPlainWord` is set at parse time and seeds `anyMatch`, so the OR pool is
    already satisfied when nothing is in it. **This cannot change a query that already works** -
    the first word of a query is governed by `|`, so the pool is empty only when the query OPENS
    with an operator, and every one of those matches nothing today.
  - **Spaces belong to the word**, as they do in World Builder, which trims nothing at the
    function or at the ImGui input. Spaced out, `watson & apartment` searches for
    watson-with-a-trailing-space and space-with-apartment, which hit 6 and 103 records against the
    85 and 156 the tight spelling hits. Stated in the help panel, in amber.
  - Hoisted out of the per-location loop: World Builder re-walks the query string for every item
    and the answer does not depend on the item. Same terms, same order, same result.
- An `[ i ]` beside the search box, hover-only, revealing the syntax panel
  (`GuideController.reds` `BuildSearchHelp`). Built once and hidden, and parented AFTER both
  columns - ink draws in child order, so a panel built up in the top strip would open behind the
  cards it hangs over. No `OnRelease` is registered: a click would cost the text input its focus,
  and the index would then need an arm in `OnProxyClick`'s dispatch chain.
  - **The panel sizes itself.** `SetFitToContent` is declared on `inkWidget`, not on
    `inkCompoundWidget`, so an `inkCanvas` has it too - the panel needs no budgeted width or
    height, the backing and frame anchor `Fill` inside the fitted canvas, and no line carries a
    wrap position, because a wrapped text has a fixed width and a fixed-width child is what stops
    a fitted parent following its content.
  - `NCZDG_OverlayBgColor()` (#040912) at full opacity, not the panel navy at 0.97. The panel
    hangs over the cards and reference text cannot be read against a thumbnail.
- Nine keys in `translations/English.reds` (`NCZDG.helpTitle`, `helpAnd`, `helpOr`, `helpNot`,
  `helpNotWith`, `helpMix`, `helpPhrase`, `helpSpaces`, `helpFields`), each carrying its own
  example, because the example words are English and a translator has to be able to swap them.
  Every example word is in the registry - `watson` 85 records, `apartment` 156, `pacifica` 14,
  `corpo` 38 - so each line demonstrates itself when typed. The operators are not translated.
- Section 3 of the in-game docs page, SEARCH SYNTAX; sections 3-6 renumbered to 4-7.
- Nineteen language slots under `translations/`, all empty but English, each wired into
  `Provider.reds`. A translation replaces one slot file and ships as its own mod, so anyone can
  publish one without a release here. Empty rather than English-seeded: a package fills after the
  English fallback, so a copied string would override newer English wording.
- `NCZoningDistrictGuide.card.json` - category, description and the Nexus header image (1300x372)
  for RCF 2.1.0's Big UI picker. Read by `DVRCF_Cards`, which is language-blind.
- `docs/TRANSLATING.md`.

### Changed

- The search hint reads `SEARCH NAME, TAG, AUTHOR - & | !`. `NCZDG_ClearLeft()` places CLEAR,
  which the `[ i ]` shifts right by 96; both sit at absolute positions in the top strip rather
  than in a flow, so CLEAR appearing cannot move the `[ i ]` out from under the pointer.
- `NCZDGLog` / `NCZDGWarn` / `NCZDGError` write through `RedLog.AppendLevel` instead of stamping
  their own `[INFO ]` / `[WARN ]` / `[ERROR]` prefix into the text. The level is a tag RedLogger
  owns, so RCF 2.1.0 colours on it and its SHOWING filter selects on it. Wrapper bodies only - all
  thirty-three call sites already chose the right level. Needs RedLogger 1.2.0+.
- RedLogger floor raised to 1.3.0 in the README and the Nexus description. Set by RCF 2.1.0 rather
  than by this mod - `ModuleExists` reports presence and never a version, so an older RedLogger
  beside RCF 2.1.0 fails the whole redscript compile.
- `release.yml`: `archive_existing_version` is false. A superseded file belongs in OLD FILES, which
  stays downloadable; archived does not.
- Vault wikilinks removed from shipped source. Redscript ships as plaintext and the vault has no
  remote, so they resolved for nobody who downloaded the mod.

### Fixed

- The German and Russian packages both declared themselves `NCZDG_English`, a duplicate class that
  fails the whole redscript compile. Never released - 1.0.0 shipped only `English.reds` and
  `Provider.reds`.

## [1.0.0] - 2026-08-05

First public release, on Nexus and GitHub together with NC Zoning Board - Core 1.0.0. Everything
below was built pre-release; nothing older shipped.

### Added

- Soft dependency bridge to NCZoningCore: compile-time `ModuleExists` guards, an `ApiVersion()`
  runtime gate, and subscriptions to the core's `NCZoning-DataReady`, `-DataRefreshed`,
  `-DataError` and `-InstallScanComplete` events.
- Layer 2 district resolver: reads the player's current district and resolves it to the
  registry's district and subdistrict names, walking the district record's parent chain
  when the most specific level is not on the map.
- District change hook, wrapping `PlayerPuppet.OnDistrictChanged`, deduplicated so one
  boundary crossing reports once.
- Four surfaces: the district-enter banner, the fast-travel arrival panel, the world map's
  district info panel, and the keybind-opened guide.
- The guide window builds a no-data state when the registry has no data: the red no-data
  headline plus the core-owned reason sentence, centred in the body. The nav, search, filter
  and cards are not built - a list of zero-count districts reads as "every district is empty"
  when nothing is known at all.
- `openOnCurrentArea` setting (RCF toggle "Open on Your District", default ON): the guide opens
  on the player's resolved district, or with the setting off on the ALL LOCATIONS row. Off-map
  opens on ALL either way.
- The fast-travel arrival panel is removed when a fullscreen menu opens (`UI_System.IsInMenu`
  delayed blackboard listener): its virtual-window host does not hide with the HUD, so inside
  the panel's 6s life it drew over the pause menu and inventory. The banner-path panel is
  HUD-hosted and never had the problem.
- The nearest-location line draws at random among near-ties: any location within 25 m
  (`NCZDG_NearestTieband`) of the closest is an equal candidate, so clustered mods of the same
  building rotate instead of pinning the line to one winner.
- The nav scrolls to the selected row at open (`ScrollNavToSelected`): row offsets are summed
  from the shared row-height constants over visible rows (layout has not run yet, so nothing is
  measurable) and written to the scroll controller as a normalised position, which it applies at
  first layout. Once at open only - never on a click, which would move the row under the pointer.

- **The guide, as a three-across gallery.** Cards carry a full-width image on top with the text
  beneath. Popup height 1760, sized so two full rows fit plus a sliver of the third. Every card is
  the same height and reserves the same image box; a location with no image shows a placeholder,
  because in a grid a short card beside two tall ones does not line up.
  - The column count is what makes a banner image affordable. Ink cannot crop, so image height
    follows width: at two columns (902 wide) a 16:9 image is 507 tall and the card reaches ~750; at
    three (~593 wide) the image is ~334 and the card lands near 620.
  - Card height is derived (image + text + button band), never typed, so the three cannot drift.
  - The action strip has its own reserved band beneath the tags. Not over the image, which lays a
    control panel across the photograph, and not sharing the tags' line with the tags hidden on
    hover, which costs every card its tags - and the tags appear nowhere else in the mod.
  - Each button carries its own chamfered fill. One rectangle spanning both buttons and the gap
    between them reads as a slab pasted onto the card. The fill cannot be dropped either:
    `cell_fg` has a translucent interior, so with none the card's text reads through the buttons.
  - The card background is an `inkImage` on `cell_bg`, not an `inkRectangle`. A rectangle is
    square, so the navy draws straight through the frame's chamfered corner.
  - **Every text cap is measured in-game, not derived.** Width arithmetic predicts ~39 description
    characters per line; the real figure is ~49. A cap cannot be derived from one measured line
    either - three lines held 133-141 characters across seven overflowing cards, because a
    proportional font gives a different count per line and per string. Title 74, description 128,
    tags 50.
  - Top strip is one row, 96 high. The count sits inside the pager row rather than above it, so
    both columns finish level and no dead space is left under the search box.
  - PREV/NEXT grey out and leave the input path when there is nowhere to page to, and the page
    number is bounded on the click as well, so a filter change that shrinks the result set cannot
    leave it pointing past the end.

- **The waypoint flow, verified in game.** SHOW ON MAP places the waypoint, opens the world map
  from script, centres it on the pin and fills the player-tracked slot, so the route draws with no
  player action. Two settings, `openMapOnMarker` and `autoTrackMarker`, both defaulting ON and both
  wired into RCF.
  - Opening the map calls `SpawnMenuInstanceDataEvent`, a protected native declared on
    **`gameuiBaseMenuGameController`**, not on `inkGameController`. An `@addMethod` on
    `gameuiInGameMenuGameController` may call it; the live instance is captured on that
    controller's `OnInitialize`. The event name is conditional on the `radial_hub_menu_enabled`
    fact, and the wrong one opens nothing with no error anywhere.
  - The map open fires from the popup's `OnHidden`, **not a timer**. `Close()` only queues the
    hide; the `ModalPopup` context is popped later, and opening the map before that puts it
    underneath a live modal context - drawn, accepting no input, context stack unbalanced.
  - The focus fires **synchronously from `BaseWorldMapMappinController.UpdateIcon`**, the moment
    the marker's controller exists. A delay has no correct duration here: `DelaySystem` runs on
    GAME time, which the open map dilates, so a 0.25s callback lands ~9 REAL seconds later.

- **Installed-mod awareness.** Each card marks whether you already have that location mod, and a
  button cycles the list between ALL / INSTALLED / MISSING / UNKNOWN. Backed by NCZoningCore
  0.3.0's detection, which needs CET.
  - MISSING answers "what is in this district that I do not have", which a two-way toggle cannot
    ask.
  - **UNKNOWN is its own view**, excluded from the two definite ones. Listing an undetectable mod
    under INSTALLED puts AMM location mods in a list the player has no reason to believe. It is
    not offered as the RCF default.
  - **Availability is a gate: the filter button is hidden without detection.** Without CET every
    record is Unknown, so a filter would either empty the list or change nothing, and neither
    answer is true. Re-checked on every Refresh, because the scan completes on session ready and
    the guide can be built either side of it.
  - **The filter lives at the top of the district column, not in the search row**, because it
    filters that column too - every district count changes with it. Placed above the nav scroll
    rather than as its first row, or it would scroll away. Districts left empty by a filter hide;
    ALL LOCATIONS never does, and a selection the filter empties falls back to it.
  - The green "N RECENT" count hides while filtering: recency is a fact about the registry, not
    about installs.
  - The install badge is cyan, on the thumbnail's top-left, shown only when installed and only
    under SHOWING: ALL. Nothing is drawn for missing or unknown.
  - RCF gains an "Open Guide Showing" dropdown for which view the guide opens on. Cycling inside
    the guide is session-local and does not write back.
  - **This raises the NCZoningCore floor to 0.3.0, and `@if` cannot soften it.** `ModuleExists`
    tests for a module, not a function, so with an older NCZoningCore the guarded arm still
    compiles and the new calls are UNRESOLVED_FN - which fails the whole compilation and takes
    every redscript mod on that machine down, not just this one.

- **Card images, via RedIMGRetriever (soft dependency).** Without the plugin the guide has no
  images and is otherwise unchanged. Clicking a card's image opens the full-size picture in a
  lightbox that closes on a click anywhere. The registry already carried both URLs
  (`ThumbnailUrl()` / `PictureUrl()`) and 296 of 297 live records populate them, so no API or
  NCZoningCore change was needed.
  - The no-image placeholder is an icon plus a caption. An atlas part that fails to resolve draws
    nothing at all and says nothing about why, so an icon-only placeholder would be
    indistinguishable from a blank card. `quest_file_failed` with "NO SURVEY IMAGE ON FILE".
  - The icon is sized to the atlas part's measured aspect (66x157, from its UV rect against the
    1640x512 texture). An `inkImage` does not preserve aspect - `SetSize` stretches the part to
    whatever it is given.
  - The lightbox scrim is fully opaque and explicitly sized. `inkEAnchor.Fill` at 0.96 opacity
    reads as clearly translucent in-game, with the guide legible through it.
  - **Fit, never fill.** Images are scaled to fit inside their box preserving aspect, so an unusual
    aspect letterboxes. Ink has no clip-children facility at all (no `clipChildren` anywhere in the
    RTTI dump), so an image larger than its box draws straight over the card's text.
  - **The layout is chosen on "is there a URL", not "has it loaded".** Those differ, and the second
    makes every card visibly jump from wide to narrow as fetches land. Only an actual fetch
    *failure* reflows a live card.
  - `PrepareDocImage` is **poll-until-ready, not a callback**: it returns `""` in flight and an
    atlas ResRef once ready, and is idempotent. Drained by a self-re-arming `DelayCallback` chain
    that starts on demand and stops when the queue empties or the popup closes - not an
    `onUpdate`. RedIMGRetriever's API is poll-driven by design; there is no event to subscribe to.
  - **`NCZDG_IdxImageBase()` is 4000 and `OnProxyClick` must test it before teleport.** That
    dispatch is a descending chain of `index >= base`, so a 4000 hitting the `>= 3000` arm first
    teleports the player across the city on a thumbnail click.
  - Two redscript constraints: there is no `continue` statement (the poll loop uses a single-exit
    `drop` flag), and an `InGamePopup` is an `inkCustomController`, not a widget - the lightbox
    parents onto `GetRootCompoundWidget()`.
  - **The lightbox closes on click, not ESC.** ESC belongs to Codeware and closes the whole guide,
    and there is no supported way to intercept it first, so the scrim is one large button. ESC
    while the lightbox is open closes the guide outright - a known limit.

- **Settings: every setting, the keybind included, in the RCF 2.0.0 F8 overlay.** RCF is optional
  in the sense that the mod runs on its defaults without it, but nothing can then be rebound.
  **Mod Settings is not used at all**, and mirroring a setting back to it is forbidden:
  `ModSettings.AcceptChanges()` is global and would apply every other mod's pending changes as a
  side effect.
- Open-guide keybind via Input Loader (default apostrophe), rebindable in the RCF panel and
  debounced against key-repeat. The row key, the `NCZDGKeybind.openGuideKey` field and
  `overridableUI="openGuideKey"` in `nczdg.xml` are one name in three places; RCF pushes the
  captured key through `RCFInput.SetKeyOverride`, and the listener matches only the action name,
  never the key.
- Optional modifier held with the open key: **any** key, not one of Shift/Alt/Ctrl, via RCF's
  `localOnly` `ModifierKeybind` row. Held state is tracked in `NCZDGModifierWatch` on Codeware's
  `n"Input/Key"` `KeyInputEvent`, which is not a UI event and exposes `GetKey()`, `GetAction()`,
  `IsShiftDown()`, `IsControlDown()` and `IsAltDown()`. One behaviour change comes with it: with an
  arbitrary modifier key there is no bounded set of others to test, so a plain `'` binding now
  fires under `Shift+'`.

- **Localisation.** Every player-facing string is a key resolved at draw time; 72 keys in
  `translations/English.reds`, the single source of truth for the mod's text. Uses Codeware's
  `ModLocalizationPackage` / `ModLocalizationProvider` - no TweakXL, no locale JSON and no LocKey
  registration. Adding a language is one file plus one line in `Provider.reds`.
  - **Reads through Codeware's `LocalizationSystem.GetText`, cached on a `ScriptableService`.** The
    global `GetLocalizedText` does **not** resolve these keys - it reads the base game's table and
    returns `""` for every `NCZDG.*` key, which renders the whole mod as its own key names. The
    system is resolved once at `Session/Ready` (by `NCZDGCoreBridge`, which as a `ScriptableSystem`
    has a `GameInstance` to give) and cached, because
    `GameInstance.GetScriptableServiceContainer()` takes no `GameInstance` - so `Brand.reds`,
    `GuideModel.reds` and `Status.reds` keep their free-function signatures.
  - **A missing key renders as the key.** An empty string draws an empty widget, which reads as a
    layout bug.
  - **Sentences are stored whole, with `{n}` / `{area}` / `{name}` placeholders**, rather than
    built by concatenation, which puts word order somewhere a translator cannot reach.
  - **Plurals are one key per form, never a stem plus "S".**
  - **The RCF panel passes keys, not text** - `DVRCF_HubPopup.LocalizeSchema` resolves tab,
    section, label, tooltip and caption itself. It does **not** touch the dropdown options array,
    so the three filter options are the one place that resolves its own strings before handing
    them over.

- Recently-updated surfacing: reads NCZoningCore's server-computed `RecentlyUpdated()` and shows it
  in three places, all in green - a "RECENTLY UPDATED" badge on each card's thumbnail, an
  "N RECENT" count on every district/subdistrict nav row, and an "N RECENTLY UPDATED" line on the
  world-map district info panel. Counts are summed over the records already held; no extra API call.
- Card sort puts recently-updated locations first, A-Z within each group; decays back to plain A-Z
  on its own as the core's recency flags expire (two-key insertion sort in `NCZDG_SortByName`).
- Card action strip reveals on hover via `OnEnter`/`OnLeave` on the card; click-to-select kept as a
  fallback. The strip has an opaque card-coloured backing, because the buttons' `cell_fg` frames
  have translucent interiors and long tag lines read straight through them.
- Card list scrolls back to the top on page turn, district change, and search edits - not on marker
  refreshes, which re-bind while the pointer sits on a card (`SetScrollPosition(0.0)`, the vanilla
  vendor-grid idiom).
- CLEAR button beside the search input, pager-styled, visible only while a query is present; clears
  through Codeware's `SetText("")`, which fires the input's own `OnInput` path.
- Hover feedback on every button: frame brightens to Archival White at full opacity, restored on
  leave. Pager frames switched from style-bound to direct tint to allow it. Hide sites reset the
  hover state by hand, because a button hidden mid-hover never receives its `OnLeave` and would
  reappear white.
- Logging through RedLogger (`RedLog.Append`), a hard dependency, into
  `r6\logs\mods\NCZoningDistrictGuide__<date_time>.log`. `Logging.reds` is not and must never
  become a `Logs.reds` - the latter carries a `native func` declaration, and redscript compiles
  every installed mod into one unit, so two mods each shipping one is a duplicate declaration that
  breaks every redscript mod on the machine. RedLogger's signature ships once inside the plugin.

### Changed

- **Player-facing vocabulary is "waypoint"**, the game's own word - its native prompt is TRACK
  WAYPOINT. "Mappin" stays internal. Config *field* names keep "Marker" because they are RCF
  storage keys, and renaming one silently orphans every saved value.
- **Auto-tracking defaults ON.** The player-tracked slot is not shared with quests: vanilla
  branches `CanQuestTrackMappin → TrackQuestMappin` against `CanPlayerTrackMappin → TrackMappin`,
  and the player branch clears only a custom map waypoint.
- Card badges sit on the thumbnail: RECENTLY UPDATED top-right in green, INSTALLED top-left in
  cyan. Both are chamfered `cell_bg` + `cell_fg` pairs from one `MakeCornerBadge` helper. The
  install indicator replaced a second accent bar.
- The HUD pin's emblem is 88 wide, down from 112, which read as oversized beside vanilla's 64x64
  icons.
- **Three log functions instead of one**, since `RedLog.Append` has no level parameter: `NCZDGLog`
  (`[INFO ]`), `NCZDGWarn` (`[WARN ]`), `NCZDGError` (`[ERROR]`). The level is written at the
  wrapper, so it cannot be typed wrong at a call site. The prefixes are padded to one width,
  because the log is read in-game as a column of plain labels in RCF's hub viewer.
- **Shipped logging cut from 54 call sites to 28.** The test applied to each: does this line answer
  a bug report you cannot reproduce? What went was per-event trace - the map-hover callback, the
  guide's `Refresh`, the banner's step-by-step resolve, the marker watcher's state dump,
  `guide key: FIRED`, and every build trace.
- **One `[CFG]` line at session ready, in place of the per-event "disabled in settings" lines.** It
  reports every setting and both keybinds, and is emitted *before* the core-present check, so it is
  in the log even when the mod is dormant.
- **One `[READY]` line replaces every lifecycle and injection log:**
  `[READY] core=<version> locations=<n> installDetection=on|off`. The map-section injection, the
  fast-travel listener registration, the RCF handshake, every guide open and every district
  crossing are silent. It is emitted once per session, not once per data refresh. What still logs
  per occurrence is what the **player** did - setting a marker, arriving at one, clearing it,
  teleporting.

### Fixed

- **The `[READY]` line reported `locations=0` on a session holding the whole registry.**
  `NCZDG_TotalLocations()` called `ArraySize(GetAllLocations())`, and `ArraySize` applied straight to
  a call that returns an array measures an rvalue temporary rather than the array. Bound to a local
  first. Only the log line read it, so no surface was affected - but the line is what a bug report
  quotes, and it was reporting an empty registry beside working install detection.

- **CTD on every world-map open.** The `UpdateTrackedState` wraps resolved the marker's identity by
  dereferencing the mappin. Vanilla's own `UpdateTrackedState` returns at
  `ArraySize(m_taggedWidgets) == 0` before touching it, and the hook also runs while mappins are
  being destroyed - and `GetMappin()` returns a `wref`, which is **not null** for a destroyed
  mappin, so `IsDefined()` passed it through and `GetDisplayName()` crashed the game. Identity is
  now resolved once in the icon path and cached to `nczdg_isOurs`; the tracked hooks read the Bool
  and make no native call for a pin the mod does not own, and `NCZDG_TintIcon` reads
  `IsPlayerTracked()` off the **controller** rather than through the mappin.
- **Clearing a waypoint left a pin on the HUD and minimap.** `UnregisterMappin` was already
  destroying it, but destroying a mappin that has ever been tracked strands its widget. Now
  deactivate → untrack (guarded, so it never drops a waypoint the player set) → destroy.
- **The card button ignored its own rename.** Two LocKeys drove one label: `btnSetWaypoint` at
  creation and `btnSetMarker` on every `Refresh`. Collapsed to one key.
- **The action strip pushed its buttons off the card** when they were widened - its width was
  hardcoded to `404.0`. Now derived from `NCZDG_CardBtnWidth`.
- **The thumbnail drew over the card's border.** `NCZDG_ImageWidth` subtracted only the left pad.
  It is now seated inside the frame, its top-left corner on the accent bar's right edge, sized
  from `NCZDG_AccentWidth` / `NCZDG_CardBorder`.
- **The tags cap could be overshot by a whole tag.** The length check now tests the prospective
  string rather than what has already accumulated. The tags widget has no wrap position, so an
  overshoot runs off the right edge of the card, which ink will not clip.

### Removed

- The dev instruments, whole files plus their call sites. `NCZDGLog` and `Logging.reds` ship;
  these were instruments, not logging, and they answered questions that are now answered.
  - `InkDebug.reds` - `NCZDG_DumpWidget`, a recursive widget-tree dumper that emits hundreds of
    lines per call. Restore it from git history at `84bd810~` for a debugging session rather than
    keeping it in the shipped tree.
  - `MapWakeProbe.reds` - the `NCZDGMapDiff` scriptable system, the mappin create/destroy/state
    diff across a map session, and the `[INST]` controller-instance census.
  - The `[PRESS]` probe in `MapMarker.reds` - a `TryTrackQuestOrSetWaypoint` wrap that logged the
    selected mappin's trackability. It read `nczdg_instId`, so it could not outlive `MapWakeProbe`.
  - The `NCZDG_DumpWidget` call in `MapPanelInject.reds`.
- `NCZDG_LogPosInBrackets` in `PopupInject.reds` - a parent-chain position walker that existed only
  to log, and was never called. The position it was written to find is the measured (56, 653) now
  hardcoded with its derivation in `FastTravelWatcher.reds`.
- The marker watcher's state trace, the autodrive route probe and the `m_lastWatch` dedup field.
  `Watch()` now does one thing: detect arrival and clear the marker.
- The track-it-yourself instructions from the guide footer (`NCZDG.routingHint`), which
  auto-tracking made redundant.
