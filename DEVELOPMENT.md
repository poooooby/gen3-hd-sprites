# WoobleView: developer guide

WoobleView's mod id is `gen3-hd-sprites` (the name it shipped under). Sprite mods find it by that
id, so the id stays.

For mod authors and contributors. Players only need the [README](README.md).

## How it works

Gen 3 draws a battle into a 240×160 canvas (Gen 1 into 160×144) and the field into a world canvas, then scales them up
by a whole number, so a sprite shrunk or moved by part of a pixel is resampled on that grid. This
mod lifts tagged sprites off it.

A "pass" is the drawing of one canvas: the battle (from `Battle.draw` to the frame's end), a
Pokédex or summary screen (a "dex" pass, from its `Pokedex.draw` or the summary's draw: FireRed /
LeafGreen's `SummaryMenu.draw`, or the Ruby/Sapphire or Emerald skin the screen stack draws in its
place; inside a battle the battle pass covers it) or the field
(`Renderer:beginWorldPass` … `endWorldPass`). While a pass runs, a draw of a tagged image is
recorded instead of drawn, and everything drawn after it goes to a fresh transparent layer. When
the Renderer blits that canvas to the window (`Renderer:blitCanvas`), the blit becomes: the
canvas, each recorded sprite at window resolution, the next layer, and so on. The game's draw
order is kept exactly: the battle HUD, text box, menus and fades stay on top; in the field, roofs
and tree tops still cover what walks under them, and the player and NPCs still sort against
tagged Pokémon.

**Shaders.** A recorded sprite is drawn later than the game asked, and the game often shares
one shader between draws (both battlers' blend, the stat change's darken and pattern passes).
So `Shader:send` / `sendColor` are wrapped (once, through a probe shader's method table) to
remember what each shader was last sent; each recorded draw keeps a copy and replays it, and
the latest values are put back after the composite or flatten. Two shaders work in the drawn
image's own pixels, which the HD texture would blow up into giant blocks, so for an HD draw
their uniforms are remapped (`PIXEL_SHADERS` in `src/hd.lua`, told apart by their uniforms):

- **The stat-change pattern** (`origin`, `size`, `flip`, `maskTex`; Sand Attack, Growl, any
  stat change): `origin` / `size` are recomputed so each HD texel reads the pattern at the
  battle pixel it covers, `flip` 0 (the mapping's sign mirrors it).
- **Mosaic** (`texSize`, `block`; Transform): the HD texture's size, and `block` in its texels.

**A quad as drawn.** A recorded draw keeps its quad's viewport (`rec.qx`, `qy`, `qw`, `qh`): the
engine may move one quad between draws (Ruby to Emerald's reflections draw every slice through
one `reflQuad`), so by the composite the quad shows only its last viewport. The composite reads
the kept numbers, and draws a moved quad through a copy of its viewport (`viewOf`, from a ring of
32 quads kept for it); an unmoved one is itself, so `quadPivots` keyed by it still finds it.

**Part of a pic.** A tagged pic drawn through a quad of its own (a `texture` + `quad` spec, the
quad not in `quadPivots`) is part of the pic: the engine draws a pic row by row, each row shifted,
for Rapid Spin, Spite, Extrasensory, Dig and a ghost wave. Each such draw keeps the whole pic's
pivot and draws only the matching strip of the HD frame, so the rows rebuild the frame. A part at
the edge of the pic's own box goes on to the frame's edge, as a big Pokemon's frame reaches past it.
A foe's faint (engine 0.4.21 on) is such a part: the pic's top rows, 8 fewer and 8 px lower a step.
`hd.sinkRows` (set by `src/gen3.lua`) gives the rows it began with (`rec.sink`), and `place` sinks
taller art faster, cut at the same ground line, so it is gone when the faint ends.

**A multiply over the field.** FireRed's and LeafGreen's shade weather (Viridian Forest, Berry
Forest, the Pok�mon Mansion, Navel Rock's summit) is one rectangle drawn over the whole field in
the `multiply` blend. On a clear layer it would darken only that layer (the tree tops, the
player), not the ground and the Pok�mon under it, so `beforeDraw` gives a field's multiply draws a
layer of their own (`"multiply"`): cleared to white, composited and flattened with `multiply`.
Additive draws need none: on a clear layer they still add to what is beneath. The battle's passes
are left as they are. `tests/drivers/field_weather.lua` shoots a map's weather with Field HD on and
off: but for the Pok�mon the two must match.

When a frame can't be composited that way it is drawn the usual low-res way, so nothing is ever
lost: a canvas swapped out mid-pass (Ruby/Sapphire/Emerald weather that reads the field), tilt
mode, a battle transition, or more tagged draws in one frame than the cap (8 in battle and the
Pokédex, 12 in the field; `cap(pass)` / `setCap(pass, n)`). Tagged draws with nothing drawn
between them share one layer. A layer is one window-sized canvas, so a high cap costs memory
only in scenes that use it.

Every clip to the game screen's box goes through `hd.scissorOver(x, y, w, h)`, never a bare
`setScissor`. LÖVE drops a scissor's fractions in units and again in pixels after the DPI scale,
so on Android's 2.625 DPI a box lost up to four pixels at its right and bottom and whatever was
under the screen showed there (a white line beside Gen 2's panel with Battle Fit off).
`scissorOver` goes out to whole units, and one more on a fractional DPI. A sprite's own clip
(Gen 1's UI sprites) stays a plain scissor.

## Papermon's Battle Scenes (`src/pmbattles.lua`)

Papermon's add-on `papermon_battles` (Papermon 1.11.0+) draws FireRed and LeafGreen single
battles in its own 3D scene, HP boxes included. WoobleView steps aside from a battle it takes,
through the same `hd.aside` / `hd.asideTick` / `hd.asidePeek` as OmniUI's (below): `Pmb.join(hd)`
chains onto OmniUI's, a pass either claims is declined, and each is asked every time so each keeps
its own frame count.

- **Which battles:** the add-on's own answer. It takes a battle by hiding the game's names and HP
  bars, wrapping `battle.status_hud_visible` at priority 1000 so that it answers last, and leaves
  one whose bars another mod already hid. WoobleView wraps the same hook at 999 (just under it)
  and 1001 (just over it), handing every answer on unchanged: shown under it and hidden over it,
  with `mod:find("papermon_battles")` running, is a battle it took.
- **Held a frame:** the host asks the hook as it draws the battle (`Ui.statusHUDVisible`), after
  that frame's battle pass began, so an answer covers that frame and the next.
- **Held to the battle's end:** a battle it took stays its own through the frames it lets the
  game draw (Oak's advice dims the screen and the add-on shows the game's own picture then), so
  no frame of it is set in another world. The host asks every frame of a battle and never
  between battles: asks more than `Pmb.GAP` (3) frames apart begin a new battle.
- **Sprite mods told too:** `enabled("battle")` is false meanwhile, as under OmniUI.

## Other UI mods: OmniUI (`src/omni.lua`)

On a screen OmniUI (mod id `omni_ui`) draws, WoobleView steps aside: `hd.beginPass` and
`hd.beginDirect` decline every pass but the field's when `hd.aside(pass)` says so, so there is
no Battle Fit, Fill Screen, Battle Text Box, Battle Scene or HD pass on it, and the game draws it
its own way under OmniUI's picture. Gen 3's battle frame sets `Engine.asideNow` before it shifts
the battlers' coordinates (`Engine.shiftOn` and the doubles shift read it), and Gen 2's battle
presenters fall back to the game's own draw.

- **Which screen:** OmniUI's own `ModernOverlay.getActiveScreen(game)`: any kind it returns (nil
  when it yields the screen). Asked once a frame (`hd.asideTick` from `hd.endFrame`), only while
  `mod:find("omni_ui")` finds it running and its `overlay` option (MODERN HIGH-RES UI) is on.
  Reached with `require("mods.omni_ui.core.ModernOverlay")`, which hands back OmniUI's loaded
  copy: a mod's sandboxed `package.loaded` doesn't list another mod's modules.
- **Held per pass:** a pass OmniUI claimed stays declined while that pass comes every frame
  (OmniUI's message box over an evolution comes and goes; the screen would switch between
  filled and not with it), and is WoobleView's again after a frame without it.
- **Not the field:** OmniUI only lays its menus and dialogue over it.
- **Sprite mods told too:** the export `enabled(pass)` is false for a pass WoobleView steps aside
  from, so a sprite mod hands the game its plain sprite there, not a stand-in nobody draws over
  (WoobleSpritePack's 64x64 battle stand-in clipped a big back such as Charizard's).
  It peeks (`Omni.peek`, `hd.asidePeek`), never asks: a sprite mod may call it every frame on any
  screen, and asks would keep a claimed pass held after OmniUI lets it go.
- **A battle OmniUI only lays its UI over (Gen 3):** OmniUI's export `themedStage(game)` (OmniUI
  0.5.2+) is false when it keeps the game's background and stage and lays only its HP cards and
  console over them, in the game's frame (`Layout.sceneFrame`: `Renderer:frameRects`'s UI
  viewport; Red to Crystal get its themed arena, `composeBattleScene`, and stay stepped aside).
  Then `Omni.shares("battle")` is true: `Omni.aside` declines nothing there and `Omni.over`
  (`hd.over`) says WoobleView draws the battle under OmniUI's UI. Gen 3's battle frame sets
  `Engine.omniOver` from it (beside `Engine.asideNow`): no Battle Text Box (`Gen3.barWanted`;
  OmniUI's console sits where the game's text box was, so the battlers keep the game's text-box
  line), and `fit.uiFrame` for the frame (`hd.endFrame` lets it go): Fill Screen still fills,
  but `hd.composite` docks the game's rows to the Renderer's frame (the view's bottom moved up to
  `by + 160 * bsy`) instead of the screen's bottom, so the text box's line meets the top of
  OmniUI's console and the scene grows about it into the rest of the screen. Docked to the
  screen's bottom, the player's Pokemon sat under its console. Battle Fit, the sizes, the 3D
  Battle Scene and the Battle Camera all run. `Omni.over` is true for the whole battle (OmniUI
  running, its overlay on, `themedStage` false), not only once `getActiveScreen` claims it: a
  battle it claimed only after the intro jumped from filled to the frame. The export is found
  once (`mod:find`) and asked once a frame; an OmniUI without it is stepped aside from.
- OmniUI's public API otherwise (menu items, option rows, summary tabs, render hooks) has nothing
  WoobleView needs.

Tests: `hd_test` (no pass on a screen OmniUI draws, the field's goes on, the hold, overlay off /
OmniUI not running; a battle under OmniUI's UI drawn, its other screens still stepped aside, a
themed stage or no export stepped aside, a battle not yet claimed drawn under its UI too, the
frame kept for one frame; the text box's line on the frame's under OmniUI, the scene still filling).

## SuperVoxel69 and Papermon (`src/fieldworlds.lua`, `main.lua` `hd.fieldAside`)

SuperVoxel69 (mod id `supervoxel69`) draws the overworld as a 3D voxel world through the
engine's render pipelines (a pipeline of that id, `required`: never OFF while the mod is on).
Papermon (mod id `papermon`, pipeline `papermon:hd`, an `ownsField` one drawing its own actors)
draws FireRed's field in 3D at each of its levels (3D, Original, HGSS: cameras on one world)
and, in Crystal, two maps (the player's bedroom, Route 29), declining elsewhere.
`FieldWorlds.LIST` names both. While one draws (`require("src.render.Pipelines").eligible(id)`:
registered, its level above 0, not broken, its `available` gate yes) Field HD steps aside:
`hd.fieldAside()`,
asked as the field's pass begins (`beginPass` and `beginDirect`, beside OmniUI's `aside`;
`stats.aside` notes it): its composite would lay flat copies of the tagged sprites over the 3D
picture. `exports.enabled("field")` still says on: Vivid Worlds keys its own sizing of its 3D
cards off it (`HdField.scaleOfPath` under `HdField.cards`: Species Sizes while WoobleView's Field
HD is on), and Vivid Worlds: OG bakes its cards at its own size either way. Asked there, not in
a `core.update` wrap: its quality hotkey and its options switch it as you play, and while it
builds its world its own wrap holds the frame's update, so no wrap after it runs. Logged when
it changes. In Gold, Silver and Crystal only while one draws the frame: `src/gen2.lua` wraps
`World:drawPipeline` (`hd.worldDrawing` counted inside it, `hd.worldScoped` once wrapped), the
people such a pipeline draws coming through `World:drawPeople` inside it; where it declines the
game's own field and Field HD come back. Battles, the 3D battle scene and the dex are
unaffected; Papermon keeps its field under the game's transition into a battle (its
`ownsField`) and does nothing in the battle itself. Tests: `hd_test` (the field stepped aside,
the battle not, the exports still on; back when its voxels are off; `FieldWorlds.aside` with a
fake `Pipelines`: off, on at any level, an erroring check, Gen 2 scoped to the draw).

### Battles in SuperVoxel69's world (`src/scene/sv69.lua`)

With Battle Scene on 3D, Gen 3 battles take place in SuperVoxel69's world while its voxels are on
(`Engine.fieldWorld()`, `FieldWorlds.on`, says `supervoxel69`). WoobleView makes the scene (spot,
camera, entrance, sizes, shadows: `Scene.forBattle`); while `Sv.on()` but not `Sv.active()` (its
world not ready) there is none: the wallpaper. `sceneFor` in `src/gen3.lua` hands back
`Sv.forBattle(s)`, a wrap reading and writing through to ours (`__index`/`__newindex`:
`Scene.step` steps ours) marked `sv69`, `look = false` (no Battle Camera: its world is sheared for
a camera from the south). A mod's battle world (`s.world`) is never wrapped. main.lua's
`hd.sceneRenderer` sends a `sv69` scene to `Sv.render`, the
rest to `Scene.render`.

`Sv.render` reaches SuperVoxel69 through `mod:find("supervoxel69").exports.lib` (its internal
table: there is no API for this). Used, all type-checked once a lib (`Sv.parts`, `stats.sv69Parts`
`ok` / `missing` / `error`), then `full.ready` and `Voxel3D.available()` each frame:
`V.generation == 3`, `V.full`, `V.source.state(ctx)`, `V.source.scene.render(state, w, h, vw,
vh)`, `V.require("Voxel3D")` (`.camera` overridden for the call, `.available`),
`V.require("Mat4").lookAtInPlace`, `V.gen3("Scene").placeAt(wx, wz)` (its ground height and
lean at our focus: 16 of its pixels a tile) and `V.gen3("Actors")` (`draw` / `blobs` swapped for
no-ops for the call: its people left out). Everything swapped is put back after, error or not;
a failing or empty draw returns nil and the composite draws the wallpaper (`stats.sv69Error`,
`sv69Nil`; `sv69Ms`, `sv69Drawn`). Checked against SuperVoxel69 0.1.16. A public hook
(`renderAt({eye, focus, fov}, w, h, {actors = false, depth = true})`) would make this sturdy.

**Its depth** is read for the occlusion: for the call `Voxel3D.beginScene` is wrapped to draw in a
slot of our own (`woobleview_battle`: its field's canvases untouched), `G.newCanvas` swapped inside
it so the depth canvas is made readable. After a draw the wrap has `depthTex`, `depthAt`, `depthAB`
(in tiles) and `footDepth[side]` (its view never turns, so hd.lua has no `lookFoot` anchors);
`stats.sv69Depth` `read` / `none` (a version without slots: drawn over all of it).

Where a spot is marked `H` (its world hides a Pokemon there and the map has no better) the battle
keeps the wallpaper (`Scene.hiddenOut`, `Sv.on`). Tests: `hd_test` (a stand-in lib: not on, CLASSIC
chosen, not ready, a mod's world, the wrap, the camera and its focus, everything put back, a
failing draw, a missing part, not Gen 3). Driver: `tests/drivers/world_battle.lua` (SuperVoxel69
installed: 3D, then CLASSIC, in one battle; without it, the wallpaper).

### Battles in Papermon's world (`src/scene/papermon.lua`)

While Papermon's field is the one that is on (`Engine.papermonField()`: `Engine.fieldWorld()` says
`papermon:hd`, any view), `sceneFor` in `src/gen3.lua` goes: a battle the add-on takes never gets
there (`src/pmbattles.lua`, above); a mod's battle world (`Scene.worlds[key]`) is as the mod gave
it; otherwise, while `Pm.active()` (Battle Scene on 3D: `Pm.enabled`; and `Pm.api()`),
`Scene.forBattle(st, key)` makes the scene and `Pm.forBattle(s)` wraps it (`papermon`,
`depthTex = false`, reading and writing through to ours as `Sv.forBattle` does); else nil, the
wallpaper.

`Pm.api()`: `mod:find("papermon").exports.battle` while `Pipelines.level("papermon:hd") == 1` (its
3D view), `api == 1` and `tilt == true` (Papermon's `docs/Battle Views.md`, our PR's export):
`draw(x, y, tall, pitch, fov, yaw)` draws its field without people around a cell's feet (cells as
the host's, `Player.px / 16`; feet at `(x + 0.5, y + 0.78)`), `tall` tiles high at the centre,
through that pitch and lens, turned by yaw (only with `turn == true`), into its own canvas at the
field's size; `project(x, y, lift)` gives a cell's feet in the last view as fractions of the
picture. No export, another api, or Original / HGSS: nil.

`Pm.render` (main.lua's `hd.sceneRenderer` on `s.papermon`) draws through our camera:

- **The picture** covers the whole screen in canvas pixels wherever the battle lays the canvas,
  `Pm.SLACK` (8) over: `hc` = the rows from the canvas's centre to the screen's farther edge,
  each way, `wc = hc * aspect`. Copied into our own canvas (its canvas is the field's too) and
  laid centred on the canvas's centre; drawn again only when the camera moves (at rest, never). One
  larger than the screen needs is kept down to `Pm.KEEP` (0.8) of its rows: Battle Fit easing in at
  the send-out asked for five smaller views, and Papermon builds its scenery again when the size
  crosses a tile (100 ms, JIT off).
- **At rest** (`cameraFor`, no Battle Camera): the stage's target (`s.to`), our pitch, our lens over
  `hc`, `tall = hc * dist / F`. The battle opens there, as everywhere (see "The opening").
- **The Battle Camera** (`L.on`): its pose through our lens; `Pm.look()` hands `Orbit.step` its
  limits there (`{ yawMax, pitchMin, pitchMax, zoomMax }`: 14 to 55 degrees, 20 degrees of turn
  with `turn`, else none, zoom out to 1.3; the floor never lets the screen's top rise more than
  `Pm.ABOVE` over the horizon).
- **Lit:** for the call the engine's `FieldView.flashRadius` answers nil (put back after, error or
  not): in a cave not lit with Flash, Papermon's shaders black out all but a circle.
- **The nudge** moves the picture so its ground under each side's stage feet (`project`) meets
  the sprites' (`Scene.FEET`, or the look's feet), within `SLACK`: measured on each view drawn.
  Route 1 measures 0.0, 0.0.

A missing, failing or empty view returns nil (the wallpaper; `stats.papermonError`). Stats:
`papermonDrawn`, `papermonFeet`, `papermonNudge`. Tests: `hd_test` (a stand-in: no views, no tilt,
Classic, a mod's world, no stage, the wrap, the pose at rest, the nudge, drawn once, the look's limits and turn, a failing view, another api). Driver: `tests/drivers/papermon_battle.lua`
(Papermon with the export, `PM_CASE` off / on / hgss / noexport / none). The export itself lives
in Papermon (branch `woobleview-battle-export` on the fork, not yet a PR).

## Generations

`Engine.wrapDex` looks at the dex and summary screens every frame, for a module that replaced its
draw, and wraps each four times at most (`DEX_WRAPS`): OmniUI wraps the same draws whenever its own
wrapper isn't the outermost, and without a limit the two wrap each other every frame, none of it
ever freed (about 5 MB a minute). It keeps each module it finds and asks `require` again only
every `Engine.DEX_RECHECK` (120) frames, so a module swapped in whole is found within two seconds:
a mod's `require` scans the sandbox on every call, about 2% of a battle's frame with the JIT off.
`Engine.usableRows` and `nearTouchControls` keep theirs too (`keptRequire`).

`src/engine.lua` wraps the Renderer's seams, which the generations that draw through the
Renderer share (Gen 1 and Gen 3). Each generation's own seams are wrapped by its adapter, picked
by `GameVersion.generation()` (`Engine.adapters`, filled in `main.lua`):

- **`src/gen3.lua`:** everything in this guide that names a Gen 3 module (`Battle.draw`, the
  Pokédex and summary screens, `Display.presentUi`, the screen stack, Battle Fit's seams).
- **`src/gen1.lua`:** Red, Blue and Yellow. Wraps `BattleState:drawClassic` (the ORIGINAL
  layout) and starts the battle pass there. The game draws its HUDs and text box into one gray
  canvas with the white field, colours it zone by zone (`drawZonePass`), then draws the Pokémon
  over it; with Battle Fit on the adapter draws the field without them (`drawHUDs` /
  `drawTextArea` shadowed on the battle), then the UI seam, then the HUDs and text box on a
  canvas of their own through the same zone pass. A WIDE battle never reaches `drawClassic`:
  the adapter wraps `WideBattle.draw` (304×144, layout `"gen1_wide"`) and starts the battle pass
  there too. Its HUDs and text box are locals of that module, drawn after the Pokémon and the
  move animation; each first asks the battle `statusHUDVisible` / `bottomUIVisible`, so with
  Battle Fit on those are shadowed on the battle for the frame and the first ask is the UI seam
  (the intro's `drawBallRow` calls, which come before the animation, are held until the seam).
  With the EXTENDED HUD (`battle:extendedHUD()`: the HUD in window space) a WIDE battle is
  drawn the game's way, as is a battle another mod draws over a world of its own (Terrarium's
  arena: `renderer.worldOverride` set for the frame). So is every Gen 1 battle while Facets runs
  (`Gen1.facets(Engine)`: `Engine.modRunning("facets")`, main.lua's `mod:find`, kept once true;
  `stats.gen1Facets` counts the frames): its BATTLE BG clears the battle's sheet in `drawHUDs`
  and lays its scene under `drawZonePass`'s picture, which the split draw broke (no Pokemon over
  a scene; under Fill Screen its blurred borders round the battle and the enemy HUD cut). Facets
  takes the lead there, and BATTLE BG WORLD is the game's. (A mod's `package.loaded` is not the
  engine's and holds no other mod's modules: ask `mod:find`.) **BATTLE BG WORLD:** the engine's
  `BattleState:bgMode()` "world" makes the battle see-through (`isOpaque` false), so the map is
  drawn and dimmed under it (`Game.worldBgBattleDim`, `Game.drawBaseInStack`); under a filled
  battle that broke its picture (with a SHADER FX preset such as retro-v3, the HUD's top rows
  ran up the screen and the UI showed twice). While WoobleView fills the battle
  (`Gen1.fillsBattle`: the battle pass, Battle Fit and Fill Screen on) the adapter's `bgMode`
  answers "world" as "white" (`stats.gen1WorldBg` counts it), not for an arena, Facets or WIDE's
  EXTENDED HUD (asked with `inBg` set, so `extendedHUD`'s own `bgMode` call gets the player's
  setting); each battle draw puts `isOpaque` back in step (`opaqueInStep`), so Fill Screen
  toggled mid-battle follows at once. BLACK and WHITE are untouched. The field
  pass is the shared one (`Renderer:beginWorldPass`, which `OverworldController` calls). A sprite
  mod should tag only what it draws in true colour: in the palette modes the world canvas is
  coloured zone by zone after it is drawn, which a window-resolution draw never reaches (Vivid
  Worlds: OG untags its sheets outside `PaletteFX.honorsTrueColor()`). The screen pass: `Game:draw`
  is wrapped to read the state stack before `Renderer:beginFrame`, and a frame whose lowest drawn
  state is opaque and neither the overworld nor a battle (the intro, the title, Oak's speech, the
  naming screens, the Pokédex, the party, the trainer card, the options, the mod manager, a menu
  over an ORIGINAL battle) is a `"screen"` pass (`Engine.fullScreen`); not while a WIDE or
  world-backed battle is on the stack. A battle is told by its class's own
  `isWideBattleLayout` (a screen's proxy may answer any method name). The SGB palettes colour the
  UI canvas as it is blitted, zone by zone, so a card's blurred backdrop is made from the picture
  blitted once 1:1 through the Renderer's blit (`flattenCard`), and drawn as it is. OG RED's
  object-palette sprites (`PaletteFX.markUiSpriteRedraw`: the intro's, the diploma's, a battle's
  party balls) are drawn again by the Renderer over the blitted canvas, at the letterbox's
  spots: over a filled screen the adapter draws them where the UI went (`Engine.overUi` with
  `hd.uiMap`, which a card and a filled battle record: an upright battle's top band moved up) and
  empties the Renderer's list. The Renderer may blit the UI canvas more than once a frame (a
  docked text box apart): a card is drawn on the first and the rest are taken as done. The
  Pokédex entry and the summary (`src.ui.DexEntryMenu`, `src.ui.SummaryMenu`) are the adapter's
  `Engine.dexModules`: a dex pass, or with Fill Screen the screen pass already running. Both draw
  their pic mirrored (`sx = -1`), which the full frame follows. Outside the ADVANCED colours a
  sprite mod's pic is in the four shades for the palette to colour, so it is tagged with
  `shades` (below). Through the zones the palette shader keeps a pixel's alpha but not
  premultiplied, so the Renderer's blit of a layer of ours (mostly clear) is done with plain
  alpha blending there (`src/engine.lua`), or each clear pixel would add its zone's darkest
  colour.
- **`src/gen2.lua`:** Gold, Silver and Crystal. Gold composites its own frame (`Game2`), never
  through the Renderer, and its battle draws the 160×144 panel straight to the window
  (`Chrome.withPanel`). The adapter wraps `BattleState:drawWidescreen` (ORIGINAL layout, white
  background): the scene is drawn into a 160×144 canvas of its own in a battle pass, its parts
  apart for Battle Fit (`drawEnemyHud`, `drawPlayerHud`, `drawBottom` shadowed during
  `drawScene`, then drawn after the UI seam under the exit fade's palette), and the pass is
  composited where the panel would stand (`hd.composite` with a plain scissored blit standing in
  for the Renderer's; `hd.endFrame` after it). Layout `"gen2_og"`. A WIDE battle the same way
  through `WideBattle.draw` (a 304×144 canvas, layout `"gen2_wide"`, composited where its 38×18
  tile panel would stand): its field (`WideBattle.drawField`) in `drawScene`, the UI seam, then
  `drawTopHud` / `drawBottomHud` under the exit fade's palette; docked to the window
  (`WideBattle.docked`, the EXTENDED HUD) it is drawn the game's way. A black or world background
  is ours too. Gold paints it round the panel after `drawWidescreen` (`Game2:paintBattleSurround`;
  for world, over the overworld it drew first, with `Chrome.worldSurround` set so
  `Chrome.letterbox` paints nothing). `present` lays the battle's white paper itself: the whole
  window when Fill Screen is on, else only the panel's box, so the world shows round it. A frame
  the battle filled the window in (`filledFrame`, Game2:draw's count) skips the surround, which
  would paint its bars over the battle (`stats.surroundSkipped`). Without that seam or the frame
  count, only a white background's battle is taken (`paperOk`).
  **No Fill Screen in Gold, Silver and Crystal** (`fit.fillAllowed` false, set in main.lua; the
  option row is dropped from their schema and `exports.setFill` cannot turn it on). Facets paints
  its battle scenes (BATTLE BG) into the panel and into the window round it
  (`render.letterbox`); a filled battle is the panel grown about its line, so the two met in a
  seam at two sizes, and other mods' Gen 2 art is drawn for the game's own screen. The adapter's
  fill paths (`view`, the stacked layout, `drawSliding`, the surround skip) stay but never run.
  A state over a battle (a script's message: the party, the PACK and the battle's other screens
  are opaque and cover it) makes Gold draw the stack again where the panel stands, the battle
  first (`BattleState:draw`). Once the adapter has filled the screen with the battle that frame
  (`hd.uiMap` is this pass's; `Game2:draw` is wrapped to count frames), that draw is skipped and
  the transform moved to where the battle's UI went, so the message box lands on the battle's
  own (over a WIDE battle, 72 canvas pixels in, the 160-wide panel's place in its 304). The field has no low-res canvas either: `World:draw` draws the map and
  people straight to the window at its zoom, already at window resolution. So the adapter wraps
  `World:drawPeople` in a **direct** field pass (`hd.beginDirect("field")` / `hd.endDirect()`):
  a tagged image is drawn in place at its spec's `scale` about its pivot (`lowPivot`, or the
  quad's feet with `anchor = "feet"`), the way a draw past a pass's cap is; nothing is recorded,
  layered or composited, and the draw order (Crystal's grass over the feet) is the game's. The
  summary and the Pokédex (`SummaryMenu:drawPanel`, `PokedexMenu:drawPanel`, which both their
  `draw` and `drawWidescreen` call) are direct dex passes the same way. Under the GbcPalette shader
  (DMG, CLASSIC, a custom palette) a `shades` frame is drawn as its shades for that shader to
  colour.

**Battle layouts.** The battle screen's canvas numbers (`fit.focus`, the HP-box rects, the
enemy's feet, the pads, the side shift's spots, the wallpaper rows...) are a layout:
`hd.layouts[name]`, picked with `hd.useLayout(name)` before a battle pass. `"gen3"` is the table
in `src/hd.lua`; `src/gen1.lua` adds `"gen1_og"` (text box line at row 96, enemy feet at 56, no
pads or wallpaper, no side shift: Gen 1's move animations are placed in the cart's coordinates)
and `"gen1_wide"` (304×144: the line at row 104, each side's 160×144 placement moved into its
region, the player's by (20, 8) and the enemy's by (136, 0)); `src/gen2.lua` adds `"gen2_og"`
and `"gen2_wide"` (the ORIGINAL's scene moved right by 72, the player's HUD by 144). A WIDE
canvas is wider than 16:9, so on a wide screen Fill Screen uses the stacked arrangement (the
UI across the width, the enemy's HP box up at the top, the scene growing between).

### HeartGold and SoulSilver (`src/gen4.lua`, `src/gen4world.lua`)

They draw nothing through the Renderer: `Game4` paints its own 512 x 384 canvas. `main.lua`
starts `Gen4.new` in place of everything above when `Engine.generation() == 4`, defines only the
`battle_scene`, `scene_sizes` and `fill_screen` options and leaves the exports answering that nothing is drawn sharp. G1R knows the
`gen4` target from 0.4.22; an older one refuses the manifest, hence `game_version`.

- **Backdrop:** `View.draw` is wrapped to lend the battle's `ui.field.scene` (and nothing for the
  ground, `near` / `far`) and, for moves, `ui.pictures.scenery`: the layer `battle/anim/Draw.lua`
  shakes, tints and fades. All are put back after each draw. The picture is a sheet (`Wide.sheet`), at
  least 512 x 256, repeating, mirrored past what the screen shows, as moves scroll it.
- **Fill Screen** (`src/gen4wide.lua`, shared with Black and White): the engine paints its field on
  a layer larger than the DS picture (`src/core/ds/FieldLayer.lua`, 0.4.25 on) and battles not. The
  battle's `View.draw` runs inside `FieldLayer.draw`, so the engine presents it like the field. While
  it runs, `love.graphics.rectangle` widens fills as wide as the DS picture (fades, flashes, the text
  box's ground). A draw onto any other canvas (a wipe's copy) stays 4:3.
  - The field scene leans its camera when it is told of a wider picture, which would lift the
    battlers off the ground: `widened` (gen4world.lua) tells it 512 x 384 until `Shading.bind`.
  - `Gen4.painter` widens the move painter's canvases. The scenery goes on through a wider quad; a
    move's own background holds leftover tiles past 256, so its mirror image is painted beside it,
    cut by the shader (`cell`): scissors take whole units only, a gap at 3.75 samples to a unit.
- **Finer moves:** `Draw.lua` paints on 256 x 192 canvases made with the graphics module it is
  passed. `Gen4.painter` stands in for that module: finer canvases, and a `unit` uniform in its
  shader. If the shader's `effect` line changes, moves fall back to the game's own coarser picture.
  The painter stays on the module (`Draw.woobleviewPainter`), as `Draw.lua` makes its tools once.
- **World:** the field's `Scene` draws again with a camera in `scene.shot`, people hidden, and all
  it lent put back. The near plane is just before the player's Pokemon, so nothing blocks the view.
- **Dark caves** (`World.lit`; weather 11, nine maps): black but for a circle round the player, so
  `Weather.dark` answers no while the battle's picture is drawn, which is tinted `World.DIM` until
  flag 2419 (Flash).
- **Ecruteak Gym:** its path over the pit is a secret, so every battle there uses one spot by the
  door (`World.GYM`), drawn without the fog but in a glow (`World.GLOW`) that ends before the path
  turns. Moving the spot or widening the glow can give the path away.
- **Spots:** `World.search` scores every tile that can be walked to from the player (round a room
  the void counts as open ground), 1 ms a frame while walking; the nearest of the best 8 is used.
  `World:ready` finishes it and draws the world once during the swirl into the battle, so the
  battle's first frame has only the game's own loading. (A driver replaces the game's update: call
  `core.update` in it, or none of this runs.)
- **3D Sizing** (`src/gen4size.lua`; single battles in the 3D world): `Size.rule` turns a height into
  a scale: metres times the pixels a metre takes at that side's feet (`ppm`, from `World.camera`:
  change them together), over the body's rows, measured once per picture (`Size.measure`). No camera
  pulls back here, as boxes, moves and particles are made for a still picture: a foe has 88 rows,
  2.4 m, hence the low ceilings (`cap`) and the higher floor (`LEAST`).
  - Heights: WoobleDex's `artHeightOf(...).standing` (an added species by its id), else the game's
    own Pokedex (`main.lua`, `heightOf4`).
  - Drawn at rest by `MotionView.battler` (given a graphics stand-in) and in moves by `Draw.lua`
    (`Show.picture`'s images remembered, scaled by the painter's `put`). `Size.scaled` scales about
    the ground under the feet, however the picture is turned; the shadow and the faint's cut too.
  - Particles stay where the game aims them.
  - No Battle Fit: the pictures always fit (80 x 80, WoobleSpritePack shrinks a tall foe).
- **Checks:** `luajit tests/gen4_test.lua`, and in the game `tests/drivers/heartgold_battle.lua`.

### Black and White (`src/gen5.lua`)

Their battles are drawn in 3D arenas by a shader that follows the transform, so `Gen5` only runs
`battle/View.lua`'s `draw` inside the wide layer, and draws the arena itself round the Bag and the
party, where the engine doesn't. **Battle Fit** wraps `Motion.actor`: the one-screen menu view
(`Camera.compact`) stands the player's Pokemon at row 124 and draws it at twice its art's size, so one
over 62 rows lost its head. Its scale is lowered to fit under the view's first row, measured at rest
(the actor with no effect under way), so its way out of a Ball isn't squashed. In doubles and triples on
two screens the camera moves as a move is picked (`Motion.menuView`): there a Pokemon stays within its
fitted sizes at the two ends of that move, or a tall one would swell on the way; when the turn passes to
the next Pokemon, it has its last size from the cut on. From Gen1Recomp 0.4.32
on, some 60 moves put a picture behind the battlers (`MoveStage:backdrop`), cut to the DS picture:
`Gen5.backdrop` carries it to the layer's edges, going on where its 512 x 512 sheet is filled
(`Gen5.filled` reads two of its pixels) and mirrored where it isn't. Options: `fill_screen`
and `battle_fit`. In the game:
`tests/drivers/black_battle.lua`; units in `tests/gen4_test.lua`.

**Battle Scene** (`src/gen5world.lua`) wraps `Lighting.draw`: the arena's sky is drawn, its floor and
platforms left out, then the field scene over it, through the camera of the battle. The field takes one
from outside, `field.gateCamera` (`project` and `axis`); `World.look` fills it in from `Camera.project`'s
eye, target and axes, `World.K` field units to a battle unit. It is told of a player who stands at the spot,
its actors are hidden (`hideActors`), and all it lends is put back (`FIELD`, `SCENE`). A move that hides the
scenery (`layers.field.hidden`) hides the map, and one that tints it tints the map.

- **Spots:** `World.search`, a coroutine given 1 ms a frame while the field is up: at most `LIST` a map and
  season, spread out, on level ground reached on foot (or by water while surfing), scored by `World.needs`.
  Its `clear` tiles are where the camera passes, at rest and drawn back for the send-out; something in one
  right before the camera costs the spot 12%, and between the drawn-back camera and the player's Pokemon
  rules it out. Tall grass counts 0.6. The nearest is used.
- **Arena kept:** no spot of `LEAST`; maps on rails or with moving floors (`NEVER`); a battle whose place
  isn't the player's (`Arena.route`, a facility, a link battle, a recording); after three errors.
- **Loaded ahead:** while the way into a battle plays (`mode == "encounter"`) the place is drawn once on a small
  canvas, so its blocks are loaded.
- **The map's rim:** blocks that belong to no map have buildings the current one doesn't know, an error in the
  engine, which never draws them that near: `lenient` draws them without.

## Battle Fit

The own-size rule below, the side shift and the player's drop apply to the classic backgrounds.
In a 3D world (Battle Scene: 3D) the battlers stand at the world's scale instead: see
**World scale** under Battle Scene.

**Own size** (`ownSize` in `src/hd.lua`, Battle Fit on, singles and doubles): a battle Pokémon
(a side's tag, not a trainer's, with a full-resolution `texture`) is drawn at its tag's own
`scale`, the sprite mod's, unless that is too big for its room (`fillScale`): then just small
enough to fit it. No sizing by species height, no pairing of the two sides, no lift for a small
back. (Until 2026-11 Battle Fit sized both sides to one scale by their species' heights, with
`sizeCurve`, `nearScale`, `sizeFloor`, `minShare` and a raise for small backs; the 3D world's
real sizes replaced it, and the classic battles went back to the sprite mod's own sizes.)

- **The room** (`fillScale`): the stand-in's box (the picture box the game draws) grown by the
  layout's `fitRoom[side]` (`up` rows above, `left` / `right` columns beside), the art kept
  inside it above and beside its feet (`lowPivot`, which stays put). The art is the tag's `art`
  box (its union over the animation), else the frame from its `top` down. The player's room
  reaches up to the enemy's HP box's bottom wherever the UI puts it over the scene (`uiTopDy`,
  `uiK`, `sceneUp`).
  - **Gen 3:** the enemy's up to the screen's top (8 rows), the player's up to the enemy's HP box
    (it stands on its pad, the UI over its lower rows as in the cart), each 16 columns wider.
  - **Gen 1 / 2:** the enemy's out to its HUD and the screen's edge (its box already starts at
    the top); the player's up to the enemy's HUD (row 32) and out to the screen's edge and its
    own HUD.
- **The camera** (`fitSolve`): only for what would leave the screen: the enemy's art under the
  screen's top, each back's whole animation (`r.top`, a head flung up) on it. The HP boxes and
  the text box may cover a Pokémon, as on the cart (`hiddenEnemyUI` / `hiddenOwnUI` in the stats
  say how much). `hd.pair` (each side's latest tag) is still kept for `topLimit`: with a pair
  the camera's top `margin` is 0.

A battle pass is cut into the **scene** and the **UI** over it.

- **The UI seam:** `hd.seam("ui")` is called right after `BallOpen.draw`, the last scene draw
  in `Ui.draw` (`src/core/game3/battle/ui.lua`), for singles and doubles alike.
- **The wallpaper and pads:** with Battle Fit on, `BattleChrome.drawTerrain` draws the
  terrain's split art, the same art the intro slide uses:
  - the wallpaper goes to `hd.backdrop`, recorded rather than drawn;
  - the two pads go through `hd.drawStage`.

At composite time:

- **The stage** zooms by `z` about `fit.focus = (120, 112)`, the text box's top centre. The
  stage is the base canvas, the scene's layers and the tagged sprites before the seam.
- **The wallpaper** zooms by `1 - (1 - z) * fit.parallax`. It is drawn straight from its image,
  wrapped horizontally and clamped vertically, so it covers the view.
- **Whole-scene draws in the scene** get a layer of their own that is not zoomed, so they still
  cover everything. These are fill rectangles and non-canvas images covering 240×112 or more,
  such as a move's background or a flash.
- **The UI** is blitted exactly as before.

The target zoom:

- For each tagged draw in the scene, the top of its art is `Y_pivot - (pivotY - spec.top) * size`.
- With `T` the highest of those tops, `target = (112 - margin) / (112 - T)` (`margin = 2`).
- Zoomed about the focus, the enemy's feet line (`fit.feetY = 72`, the bottom of its pic box)
  would sink into the player's HP box. Past the point where it would go below
  `fit.feetMax = 76`, the stage also rises by `lift = 112 + (72 - 112) * z - 76`, which holds the
  feet on 76. The target is then `(76 - margin) / (72 - T)`.
- Either target is clamped to `[zMin, 1]`. `zMin` is 0.4, enough for the very biggest (Lugia,
  Koraidon). The wallpaper does not rise: its rows below y = 112 are hidden by the text box on the cart, so its bottom edge stays on the text box line.
- **The player's own Pokémon** is a tag with `side = "player"` and a `body` box (its resting
  pose). With one in the scene, the camera is the largest zoom, with the least extra rise (up
  to `fit.extraMax`, 48 px), that keeps:
  - **The whole animation on screen, always:** its art top over the whole animation (`top`)
    stays under the screen's top. A head Blacephalon throws only has to stay on the screen.
  - **Headroom:** the resting body's top is no higher than `fit.backTopMin` = 44, the enemy's
    HP box's bottom (y 16–44; the tallest cart back sprites, Tyranitar, Steelix and Meganium,
    start 8 px lower, at row 0 of the 64×64 back box centred at y = 80 + 4), so the head never
    sits behind it; with the box raised (`topGap`, Fill Screen) the headroom
    rises with it. On Gen 1 / 2 it is the enemy's HUD's bottom (row 32).
  - **The player's own side:** at most `fit.maxHiddenOwn` (30%) of the body under the
    player's HP box plus the text box and everything below it (`fit.ui.player`, `fit.ui.text`).

  Levels are relaxed in order: own side first, then headroom. When no allowed zoom gives the
  headroom, the looser levels only choose the rise at `zMin`, never a closer camera, since the
  limit is still the nearest to the headroom (Eternatus would need about 0.35). If even the
  loosest level fits nothing there, the zoom is `zMin` with no extra rise. Without headroom, at most
  `fit.maxHidden` (half) of the body may sit under the enemy's box. The search steps the zoom
  down from the enemy's own fit in `fit.zStep` (0.005) steps, and the rise in 1 px steps.
  Below about 90% zoom the enemy's feet rise also lifts the player's Pokémon, and the search
  accounts for it. The rise is capped where the enemy's art would leave the screen's top.
  Results are remembered by their inputs, since an animation repeats its frames.
- **Side shift:** zoomed out, the two Pokémon and their pads crowd the middle, so each side
  moves back toward its unzoomed spot. The enemy's spot is x 176 and the player's is x 72;
  the shift is `(spot - 120) * (1 - z) / z`, capped at `fit.shiftMax` (40 canvas px) so an
  effect drawn there stays inside the canvas. It follows the zoom from a battle's first frame,
  so nothing moves when a turn starts. Singles only.
  - **Only a tagged side moves:** a side shifts only when its Pokémon is a tagged draw that
    frame (drawn, or reported by `hd.prefit`). An untagged Pokémon (no sprite mod) is drawn by
    the game where it always is, so its pad and the engine's coordinates stay there too.
  - **The library moves** the Pokémon, the pads (`hd.drawStage(image, x, y, side)`) and the
    trainers. `src/engine.lua` tags the `TrainerPic.front` / `back` images with
    `side, trainer = true`. The player's back pic also gets `pinBottom = 112`. Its frame's
    bottom is put exactly on the text box's line, however the camera moves or its side drops,
    so it still reads as a whole sprite standing behind the box. It moves only side to side,
    and so does the send-out origin (its hand).
  - **The engine's coordinates move too,** before each battle frame:
    - `AnimCoords.SINGLES`, which move animations aim at;
    - `Anim.ENEMY_MON` / `PLAYER_MON` (ball targets, the catch, a switch);
    - `Pokedude.sendOutOrigin`, where the player's ball leaves the trainer's hand.
  - **Double-shift guard:** a Pokémon drawn inside `Anim.drawParticles` (an afterimage, a
    move's copy of it) is flagged `inAnim` and not shifted again.
  - **Aimed at the body (the 3D world's singles):** a move aims at `AnimCoords.SINGLES`, the
    middle of the cart's 64 px pic box (the foe's row 40, its feet at 72). A Pokemon drawn at
    its true size stands at its feet, so a small one's body lies well under that, and an
    effect landed over its head (more so zoomed in on it). `fitStep` notes each side's art
    middle where it rests (`(artTop + feet) / 2`, canvas px, unzoomed; trainers left out) as
    `fit.aimEnemy` / `fit.aimPlayer`, and `Engine.shiftCoords` puts `SINGLES[1].y` /
    `SINGLES[0].y` there (else their own rows, the player's with its shift). Not the intro's
    `ENEMY_MON` / `PLAYER_MON` (ball targets).
  - **Effects grown with a giant** (the 3D world's singles, `fit.fxGrow`): `fitStep` works out
    each side's growth, its world scale over the sprite mod's own (`e.k / spec.scale`), at
    least 1, at most `fit.fxMax` (4): `fit.fxEnemy` / `fit.fxPlayer` (a Wailord before a
    Pikachu 1.69, the Pikachu 1). `Engine.shiftCoords` hands over the line the moves run
    along, `fit.fxLine` (player's aim to the foe's), while either grows. The wrapped draw grows
    each piece of a move's animation (`hd.inAnim`; not a tagged picture, a canvas, or one
    `fit.fxBig` (0.6) of the canvas across: a background) about its own middle by the factor
    where that middle lies on the line, the player's at 0 and the foe's at 1 (`fxFactor`): the
    current transform scaled about that canvas point for the one draw. A beam's pieces widen as
    they near a giant, a cone; positions stay where the move puts them. `stats.fxGrown`.
  - **Not fitted:** trainers are left out of the fit itself.
- **The intro's scrolling grass** (`BattleChrome.drawEntry`): on the cart it is a background
  layer that wraps sideways, but the engine draws it as one screen-wide image. With Battle Fit
  on it goes to `hd.band`, which draws it at the scene's zoom, repeated across the whole view's
  width. It zooms about the text box's line but does not rise with the camera, so its rows stay
  where the cart puts them. Each entry is a strip whose art ends at that line (grass, dunes,
  waves; transparent above and below). On the cart the text box spans the screen and hides
  what is below the line; beside a filled screen's narrower text box the field would show
  there. So a strip that ends on a solid row (`hd.solidRow`: the last row at least nine tenths
  opaque, read back once an image from a canvas) repeats that row from under it down to the
  view's bottom, and grass that sinks out of sight sinks beside the text box. A strip with no
  solid row (the speed lines) is clipped at the line instead.
- **The intro's black bars** (`stage.win0`, two rectangles `ui.lua` draws after the UI seam):
  `src/engine.lua` (`Engine.introWindow`) hands the rows to `hd.window(top, bottom)` each frame.
  With Fill Screen the two rectangles are recorded as one `win0` item instead of drawn in the
  UI's box, and the composite draws them across the whole view, opening about the scene's
  middle row in the view's proportions (shut: the screen is black; open: both reach its edges
  together). They no longer cross the stacked layout's split, so they never unsplit the UI.
  Without Fill Screen they are drawn as the engine drew them.
- **Moves' effects at the canvas's sides** (Fill Screen): the zoomed scene is wider than the
  240-px canvas, so an effect drawn to the canvas's sides would stop there. Two kinds of draw
  in the battle's scene are carried on to the view's sides:
  - **Edge layers:** a filled rectangle or polygon reaching either side, or an image, canvas or
    line spanning the width (Fake Out's black curtains, a procedural wave), goes in a layer of
    its own (`cur.open == "edge"`; `stats().edge` counts them). The composite draws it at the
    scene's zoom through a quad over the whole view, the canvas sampled clamped
    (`drawEdge`), so its first and last columns (and its top row) run on. A sprite only
    crossing a side is not one: it would smear.
  - **Background bands** (`wideBackground`): a quad of an image wrapped `"repeat"` across,
    spanning the width, upright, but not over the whole canvas (Surf's and Muddy Water's wave,
    which the engine draws as up to three bands of its BG tilemap with their own blend). It
    is recorded as a `wide` item with the quad's viewport as drawn (the engine moves one quad
    from band to band) and drawn across the whole view with its shader and blend
    (`drawWide`): the tiles continue sideways. Surf draws its water only down to the text
    box's line (the cart's text box hides the rest), so a band reaching the line continues its
    tiles on down to the view's bottom, beside a filled screen's narrower text box. Nothing
    continues upward past the canvas's top. `stats().wide` counts them.
  - **Whole backgrounds** (a quad the canvas's size, over the whole scene) are left as they
    were: a `screen` layer stretched to cover the view, since many backgrounds hold unrelated
    rows below their visible 160.
  - **Planes** (`planeTile`; with or without fill): WoobleDex's Gen 9 animations (its `NdxEss`
    task) draw an Essentials plane, a background or foreground repeated across the screen, as
    copies of one atlas rect on a grid from the canvas's top left, scrolled (`drawPlane`:
    Surf's foe-side wave, 286 x 480, rising; Steam Eruption's mist sliding sideways). Together
    they always cover the canvas, alone they don't once it scrolls, so each copy was zoomed with
    the scene and cut off at the canvas's edges. An upright, unscaled quad at least 48 px a side
    reaching over the canvas's top left corner starts a run (`cur.plane`); the same picture next
    on its grid continues it; the run is one `screen` layer, as a single whole background is.
    `stats().plane` counts runs.
  - **Rows** (`rowTile`, `drawRow`; with fill): pieces of one width side by side across the
    canvas, sharing their top or bottom row (WoobleDex's Surf from the player's side: its wall
    of water, the crest and the water pieces by turns, placed on Essentials' screen). Upright,
    unmirrored quads at least 64 px wide; once a pass's pieces reach both sides, each the last's
    width along, a `row` item is recorded (it opens no layer). The composite carries the row on:
    an end piece that carries it (`carryLo` / `carryHi`, below) repeated out to the view's
    sides, and a piece reaching the text box's line (the cart's text box hid the rows below it)
    run on down from its foot (its last texel row) to the view's bottom, inside the canvas's box
    too. The row's own pieces are drawn in their layer, or uncut past the canvas's edges
    (`freeDraw`, below). `stats().row`.
  - **Mosaics** (`mosaicPiece`): big upright quads (48 px a side or more, none covering the
    scene alone) drawn one after another that together cover the canvas down to the text
    box's line (Seismic Toss's starry sky: six different tiles in two rows, so no row repeats).
    Seen covering it in a battle pass (`self.mosaicNext`, keyed by picture and viewport), its
    pieces are `screen` draws in the next (`self.mosaicNow`): one whole-scene layer, a frame
    late.
  - **Effects past the canvas** (`freeDraw`, `drawFree`; with or without fill): a layer is the
    canvas's size, so a move's effect drawn partly past its edges was cut off there, though
    zoomed out the view shows past it (a slash on a giant near a side, a burst low on the
    player's side). An image draw in the scene that crosses an edge (its corners through the
    draw's own rotation, scale and origin, and the transform: partly on the canvas, partly off;
    one wholly off may be parked there to hide it, unless a move's animation draws it,
    `hd.inAnim`, within a canvas's size of the canvas: a giant of the player's stepped out past
    the left side has its moves aimed at its middle there, x -49 for a Wailord) is recorded as
    a `free` item, its quad's
    viewport as drawn, and replayed in the composite at the scene's mapping, clipped only by the
    view. Up to 48 a pass (`freeMax`), the rest in their layer as before. A row's pieces
    crossing the edges are drawn this way; the row adds only what lies past them.
  - **Which end carries a row on:** the row's lowest piece (its body: a wave's water, the
    crest standing taller above it), and a piece seen repeated in a row before (`rowSeen`,
    weak by picture), even when it shows only once in this one (Muddy Water's last frames); the row's run-on is also drawn inside the canvas below its pieces' feet. A row
    no longer opens a new layer after it.
  - Checked in game with `tests/drivers/ess_scene.lua` (WoobleDex in mods/: its animations in a
    3D battle, both sides, shots and frame times; `MOVES=`, `HD_PLAYER` / `HD_ENEMY`, `HD_SIZE`):
    Spacial Rend, Springtide Storm, Seed Flare, Shadow Force, Surf, Spectral Thief and Steam
    Eruption cover the view at zoom 1, 0.49 (a Wailord) and 1.8 (two small ones), wide and
    upright. `move_edges.lua` logs `plane` and `row` per move. `COVER=1` measures every 6
    frames how much the view's outer 8% a side and its middle 30% changed from the battle before
    the move: "boxed" when the middle changed (over 30 of 255) and the sides did not (under 6),
    a background stopped at the canvas's box; all 168 WoobleDex animations with a background or
    big screen pieces are swept that way at Wailord's zoom (0.49).
  - **Effects that stop at the text box's line:** the cart's colour fade (`P.drawColorEffect`,
    Encore's and Flatter's dimming, through their spotlight's window) covers rows 0 to 112
    only, since the text box hid the rest. A `screen` or `edge` layer whose draws all end on
    the line (`markBottom`: `toLine`, none `below`) runs its last row on from the line down to
    the view's bottom (`runDown`), beside a filled screen's narrower text box. A layer with
    anything below the line (a whole background) does not.
  - `tests/drivers/move_edges.lua` plays every move from both sides and logs which ones
    open edge layers, background bands or whole-scene layers (`stats().screen`), with a
    screenshot of each. In Emerald: edge layers for Fake Out, Encore and Flatter; bands for
    Surf and Muddy Water; whole-scene layers for about 60 moves (Psychic, Night Shade,
    Thunder, Sandstorm...), all of which already cover the view.
- **The player's pad stays tucked** under the text box for scale: on the cart its top 11 of
  32 rows show (`fit.padTop` 101, `fit.padRows` 32).
  - **How:** pulled back, the player's side is lowered by `shift.playerY` (canvas px before the
    zoom) so that only `padRows * (1 - fit.padTuck)` (8 of 32, `padTuck` 0.75) show at `zMin`.
    This blends from the cart's 11 at zoom 1, so nothing jumps, and it cancels the camera's
    rise for that side.
  - **What moves:** the player's pad and Pokémon; the trainer stays anchored to the text box.
    The engine's coordinates go down
    with them: `AnimCoords.SINGLES[0].y` and `Anim.PLAYER_MON.y`.
- **No lift for a small back:** a back stands on its pad where the game puts it, however
  little of it shows over the text box (`shift.playerRaise` stays 0; the engine's coordinates
  still read it). Until 2026-11 a small back was raised until enough of it showed.
- **Battlers as they rest:** before the UI seam, `src/engine.lua` (`Engine.prefit`, inside the
  battle's draw) asks `Pokemon.frontPic` / `backPic` for both leads, so a sprite mod hands over
  its battle pics. It hands each to `hd.prefit(side, image, x, y)` at the spot
  `Ui.battlerSpriteCenter` gives (origin 32, 32). The fit uses these resting placements for
  their sides instead of the drawn pics. So in a trainer battle the camera is framed for the
  Pokémon before they are sent out, and a send-out jump or an attack's lunge never moves it.
  In a double battle each battler still in (not `st.absent`, HP above 0) is reported on its own
  unshifted spot (`home.doubles[id]`, `Ui.battlerSpriteCenter(id, ...)`), keyed by its id
  (`hd.prefit(side, image, x, y, id)`); a side with any report is fitted by its reports alone.
  Without this, the target cursor (which hides the picked foe every other beat:
  `Ui.targetHidden`) moved the camera with each blink. Portrait was worst: Fill Screen's
  growth jumped every few frames. Drawn pics are used where nothing was reported (Red to Crystal).
- **The 3D world's single battles frame what is out** (`live` in `fitStep`: `tuned()`, not a
  double battle). `Engine.prefit` passes each lead's `present` (`hd.prefit(side, image, x, y,
  nil, present)`): false while its sprite is not up (`Anim._present[0 / 1].visible`, false
  before its send-out and after its faint, withdrawal or Fly). Such a record (`rec.out ==
  false`) is still sized but not framed, nor is its side's drawn art (a send-out grows it). The
  adapter also reports the opposing trainer (`hd.fieldTrainer(Anim._stage.trainer.enemy.visible)`,
  `cur.trainerOut`). The camera starts each battle at zoom 1 with no rise (not at its target),
  pulls out for the foe once it is out, and is framed again when the player's is; the zoom-in
  for small ones waits for both. A side that was out (`fit.wasOut`) and is not holds the target
  (`fit.target` / `extraTarget`) and the HP box (no re-placement) until a Pokémon is out again,
  the next one reported before its send-out included. The trainer shown with no foe out (its
  intro, its last words) sets the target to zoom 1, settled at once, so the trainer is drawn at
  its size. Not held back by `fit.turn` (below): framed at rest and only as the Pokémon come
  and go, it follows a send-out mid-turn. Until 2026-11 both leads were framed from the
  battle's first frame, before either was out, and a faint let the camera come back in.
- The zoom snaps to the target at a battle's first frame (the 3D world's singles: at 1) and
  eases out about 20% per frame. The extra rise eases the same way.
- It eases back in about 5% per frame, but only after the target has stayed larger for 45
  frames.
- **Not back in while a turn plays.** Before each battle pass the adapter calls
  `hd.setTurn(on)`: Gen 3 when `Battle._phase` is anything but `command`, Gen 1 any
  `BattleState.phase` but `menu` / `moveSelect` / `mimicSelect`, Gen 2 any but `menu` /
  `submenu` / `moves`. While `fit.turn` holds, the zoom and the extra rise may still pull out at
  once, but the hold never counts, so they never come back in. Fill Screen's growth (`fit.grow`)
  does not grow back meanwhile either. Back at the menu the 45-frame hold applies and it eases
  in. Without this, a move that swells, lifts or lunges a Pokémon for a moment (Bulk Up,
  Growth, a jump) pulled the camera out and let it back in, move after move. That happened
  wherever no resting pose is reported: Red to Crystal (and Gen 3's double battles, before
  they reported theirs).
- A frame with no UI seam (the post-catch Pokédex scene) is not zoomed; it fills as a whole
  screen (see Fill Screen).

With no `top`, the frame's own top row counts, empty margin included. Pass `top` (the first
row of art, the highest over the animation) so the camera fits the art and not the frame.

**The player's pad, whole** (`src/pads.lua`). The cart stores only the top 11 rows of the
player's pad, because the rest is always under the text box, and a raised camera would show
that cut. On every FRLG and RSE terrain the player's pad is the same 128×32 oval as the
enemy's, 112 px left and 53 px down. So the enemy pad is copied there, once per terrain:

- Every pixel inside the oval is copied.
- Outside the oval, only pixels that differ from the wallpaper are copied: the rim, tufts and
  rocks. The pad tiles' ground corners would not line up with the wallpaper's 4-row stripes
  53 rows lower.
- Everything else is transparent.

The art is read back from the images the game imported from the player's ROM, so nothing is
shipped. A terrain whose enemy pad does not fill the oval, or is mostly ground, keeps the
game's own pad.

**The ground below the text box.** The wallpaper's own rows end at y 112 (the cart's rows
past it are black, hidden by the text box). Below that line, its ground band, rows `fit.ground`
104-112, repeats down to the view's bottom. So a zoomed-out scene, a filled screen or a text
box moved off the screen (Kanto Gear's "gear" battle view) shows ground, not a black band. A
redraw of the recorded wallpaper image inside the scene is skipped, because the recorded one
already covers the view.

**Fill Screen** (`fit.fill`, option `fill_screen`). The Renderer is asked for the whole view
(`Renderer:frameRects()`, passed to `hd.composite` as `view`):

- **The rows it may use:** `src/engine.lua` (`Engine.usableRows`) passes `view.top` (below the
  safe area's top, a notch) and, on a tall screen with on-screen touch controls and no cutout,
  `view.bottom`: the top of the controls (the highest `TouchControls:layout()` zone except the
  corner hotbar button).
- **The enemy's HP box raised** (Gen 3, `fit.topGap` = 2 UI px; a double battle's foes' two
  boxes moved up as one, since 2026-11): on a wide screen the
  battle fills, the top band (the rows above `fit.split`) is blitted so the enemy's HP box's top
  (`fit.ui.enemy[2]`) is `topGap` under the screen's top, the player's HP box's gap over the text
  box, as the stacked arrangement moves it (`dyTop`, `banded`; `noteUi` records it for `uiMap`).
  The fit sees it there (`fit.uiTopDy`), so the player's Pokémon has the rows it left. Not on a
  frame whose UI crosses the split (the straddle guard), not with Fill Screen off
  (the game's own frame). In a double battle the band's row `fit.chipRowsDouble` (0) is what
  stays on the screen (`bandTop` in the composite, the raised and the stacked placings both),
  not the upper box's top (row 5): WoobleDex's stat chips stand in columns beside the foes'
  boxes from the band's first row, and with the boxes raised to the screen's top a column's
  first chip was cut off. Always, chips or none, so the boxes never jump when a stat changes.
- **Gen 2's intro slide** (`drawSliding` in `src/gen2.lua`): the game slides its halves in the
  way the cart's scroll does (`BattleAnimView:presentSlide`: bands blitted row by row, shifted,
  the back pic over them from the right), inside its 160-px panel. With Fill Screen the panel is
  drawn unshifted, the enemy's pic moved by the top band's offset (`slideOffsets`) and the back
  pic by its own (`slideBackpicOffset`), every pic at window resolution (an untagged one, a
  trainer's, tagged for the frame as `{ side, trainer = true }`), the intro's `BLACKOUT` palette
  a dark tint (a shader would send a full-colour frame back to its stand-in). So both are on the
  screen from the first frame. The bands' scroll of the paper is not kept.
- **Wide** (that area no taller than the canvas's 3:2): the UI keeps the Renderer's
  whole-number scale, docked to the bottom, centred. The scene is scaled about the text box's
  line by the smaller of the height fit `(text box line - top) / (112 * scale)` and the width
  fit, never below 1.
- **Tall ("stacked"):**
  - **The UI** spans the width: `U = width / 240`, rounded to two decimals. A non-whole `U`
    draws each UI layer pixel for pixel at `ceil(U)` into a canvas of its own (`sharpen`),
    which is blitted down smoothly. Every UI pixel is the same width, with edges at most one
    screen pixel soft. The `blit` closure's `zk` keeps a zone list on its pixels.
  - **Two bands:** rows from `fit.split` (66) down (the player's HP box, the text box, the
    menus) dock to `view.bottom`. The rows above (the enemy's HP box, the party balls) are
    blitted, clipped, `dyTop` UI px higher.
    - The fit sees that band at the top of the screen (`fit.uiTopDy`): its HP-box rect and the
      back headroom (`backTopMin`) move up with it.
    - The enemy's HP box (a double battle's two foes' boxes too) has its top `fit.stackGap` (2) UI
      px under the scene's top in every game:
      its canvas row 0 at the scene's scale, or the screen's top when the scene reaches it (as
      `topGap` on a wide screen). Gen 1 / 2 have it on the cart's top row. It never moves with
      the art; the fit sees it there, the upper limit for the player's Pokemon. The spot
      (`fit.anchor`, UI px) is held while a turn plays (Gen 2 fits drawn pics, so a lunge may
      pull the scene out a little) and eased (`inRate`) to the scene's top between turns; set
      afresh each battle. (It used to hug the highest art, `fit.artTop`, and bounced on a
      phone with every move that drew a Pokemon lower, Gen 2's Body Slam, and with sprites
      animating at the menu.)
    - **The straddle guard:** a visible UI draw that crosses the split but does not cover the
      whole canvas (the level-up window, the intro's closing wipe) sets `cur.uiStraddle`. That
      frame's UI is drawn in one piece.
    - **The enemy's HUD as its own layer:** a game that draws the enemy's HUD through a call of
      its own puts `hd.seam("uiTop")` / `hd.seam("uiTopEnd")` round it (Gen 2's
      `drawEnemyHud`, WIDE's `drawTopHud`). That layer is then the top band, moved whole, and
      the rest of the UI stays put, so the straddle guard is not needed: what mods draw inside
      the call goes with the box (Facets' BATTLE UI boxes, National Dex's chips under it), and
      what they draw by the player's box stays there. National Dex's Stat Hints stack the
      player's chips up from its box past the split row; on the rows' banding that was a
      straddle every frame, and the enemy's box dropped to its cart spot over the player's
      Pokemon. Gen 1 and Gen 3 keep the rows.
  - **The scene** grows by `fit.grow` about the line into the space above, up to the top, its
    sides cropped. It grows only as far as both sides' art (`fit.span`: each side's frame
    across, zoomed, shifted) stays `cropMargin` clear of the edges. It is centred and moved
    sideways only as far as that needs (centred on the art when it is wider than the screen).
    The platforms count as each side's art (`fit.pads`, their ovals across: the enemy's 112 to
    240, the player's 0 to 128), so neither is ever cropped. Until the Pokemon are seen,
    `spanDefault` is the two platforms. `grow` eases like the zoom.
  - **The sides slide in** when the width stops it short of the top: `fitStep` gets the art
    width the growth needs (`fit.wantW`) and moves the enemy left and the player right
    (`shift.enemy` / `shift.player`, so attacks follow).
    - A back whose body's top is below the enemy's feet (`feetY`) may slide until the
      centres line up.
    - One level with the enemy may stand in front of its platform, over up to `overlapFoe`
      (30%) of the enemy's frame.
    - The player's share stops at its own HP box's left edge; the enemy takes the rest.
    - The slide is at most `fit.inwardMax` (48) canvas px in all, so each side stays near
      its own spot.
    - Both Pokémon must be tagged; otherwise nothing slides, and the scene keeps both
      platforms whole at the cart's layout.
  - **`fit.topY`,** the canvas y of the area's top in scene pixels (negative with sky above),
    is the highest art may rise, in `fitZoom` and the solver. So a tall foe rises into the
    sky instead of the camera pulling back.
  - **No controls below** (`view.bottom` nil): the whole block is raised by `fit.raise`,
    settling over a few frames, until the sky over the HP box equals the ground under the text
    box.
- The wallpaper, ground band and intro grass cover the view's full width and height either way.
  When the view reaches above the wallpaper's top row (sky above the battle), the wallpaper is
  scaled up evenly about the text box's line until its top row reaches the screen's top, rather
  than its top row being stretched: its zoom is the larger of the parallax zoom and that one.
- **The fit sees a smaller UI.** Over the bigger scene the UI covers less of it, so its rects,
  `feetMax` and `backTopMin` are shrunk by `fit.uiK = 1/f` about the focus before the search.
  That is why a filled widescreen battle pulls back less.
- **Whole-scene layers** (a move's background, a flash), and UI draws over the whole canvas (a
  fade), get a layer of their own, cover-scaled to the view.
- **Whole screens (`compositeCard`):** an opaque draw over the whole 240×160 canvas after the UI
  seam (the summary, nickname, party, bag, the Pokédex page, evolution, a mod's screen, a fade at
  full black) sets `cur.uiCovers`; a frame with no seam at all is the caught scene. Either is one
  picture:
  - it is scaled as far as it fits the usable rows (`view.top` to `view.bottom`), sharply through
    `sharpen`, centred, or docked above touch controls;
  - tagged draws on it (its Pokémon) go at that scale;
  - the rest of the view is the picture blurred (`fit.cardBlur`): the pass is flattened
    (`flattenCard`), averaged down to a quarter (`blurCard`: each halving with linear filtering is
    an exact 2×2 average), given two Gaussian passes across and down, then blitted dimmed to
    `fit.cardDim` and grown to cover the whole view behind the picture;
  - after the picture and its draws, the backdrop is blitted again through `FEATHER_SRC`, clipped
    to the picture: opaque at an edge with a gap beside it, gone `fit.cardFeather` game pixels in,
    so the picture fades into it (an edge on the view's border does not fade);
  - without the blur (`cardBlur = false`, or a device that cannot make the shader) the view
    continues the picture's edges instead: the flat pass blitted again with one canvas pixel as
    wide or tall as each gap, clipped to it. A clip is cut to whole pixels, so each clip reaches
    over the picture's edge pixel (`ceil` / `floor`), or a column is left unpainted at a scale
    that puts the edge inside a pixel (2560×1369). `stats().card` counts these frames;
  - a half-faded cover is not one: the battle keeps its fill, and the cover spans the view.
- **Double battles (`hd.setDouble`):** `Battle.draw` hands over both sides' HP boxes, from the
  engine's `Healthbox.center`. The foes' feet stop at the top of the player's upper box, a back's
  head stops `doublesGap` under the foes' lower box, and `split` falls between the two sides.
  With no tagged foes the scene is not raised. `tests/drivers/doubles_battle.lua` shows foes of
  each size, one window size a run (`HD_ATTACK=1` adds a turn of moves).
  - **Aim:** `AnimCoords.DOUBLES` follows the side shift, so moves land on the shifted Pokémon.
    The battle draws its battlers from that table too: hd takes the shift back off a tagged one
    when recording it, and while the battle draws, the table's rows are the unshifted ones
    (`Engine.doublesY`), because the game caps how low a double battle's back may stand.
  - **`shiftMax`** is `doublesShiftMax` (16): the outer battlers stand near the canvas's edges,
    and a move's effect is clipped to the canvas.
  - **Tall screens (`sceneUp`):** with the rows to spare, the scene's line stands above the
    player's two HP boxes, so the stack is foes' boxes, scene, player's boxes, text box. `uiY` and
    `uiRect` take it into account. `doublesSlack` lets an HP box's empty rows cross `split`.
- **Boot screens:** a `Display.presentUi` frame of kind `"boot"` (the intro movie, title, main
  menu, options, the professor's speech, the naming screens, a mod's boot screen) is a `boot` pass
  (`hd.enabled.boot`: Battle HD, Battle Fit and Fill Screen all on). It is composited even with
  nothing tagged, always through `compositeCard`. `tests/drivers/boot_cards.lua` plays through
  them with the buttons.
- **Screens over the field:** a frame the display draws with no field behind it, because a
  screen-stack layer is `fullscreen` (the Pokedex, party, bag, options, mods, trainer card,
  region map, PC boxes...), is a `screen` pass. It starts in the `Renderer:beginFrame` wrapper
  when the frame is opaque, no battle is active, `Stack.fullscreen()` holds and the frame is not
  `Display.presentUi`'s (`Engine.presentingUi`). Like a boot pass, it needs `hd.enabled.screen`
  (the same three options), is composited even with nothing tagged, and always goes through
  `compositeCard`. A Pokedex or summary drawn in it is in-pass (`stats().dexInPass`). With
  Pokedex & Summary HD off the pass is `plain`: its tagged images are drawn as they would be
  outside a pass. `stats().screenPasses` counts them. `tests/drivers/field_screens.lua` opens
  each start-menu screen.
- The outward side shift keeps its `shiftMax` cap: effects are still drawn in the 240-px
  canvas. The stacked layout's inward slide needs no cap.

**Frame-scoped tables.** A pass's table, its records and its items come from pools that two
frames take in turn (`pooledPass`, `pooledRec`, `newItem`; `hd.endFrame` swaps them): a pass is
composited or flattened the frame it is drawn (a field pass ends with the world pass), so a pool
is filled again only the frame after next. A record keeps its `color`, `blend` and uniforms
tables; an item is emptied; an untagged draw's record shares one empty spec (`NO_SPEC`: specs
are only read). So **passes are told apart by `cur.serial`, never by the table**: `uiMap.serial`
(set with `uiMap.cur` by `noteUi`) is compared in src/engine.lua and src/gen2.lua, and the
battle bar's pass in src/gen3.lua is its serial. The composite's blit is one function over a
kept state (`bs`), its box, view and rects kept tables (`clipRect(..., out)`), and fitStep's
battlers are summed by `takeRec` into `takeF`, not a closure. Measured with the JIT off and the
GC stopped (2026-11-22): battle with the 3D scene 57 -> 36 KB a frame in all, of which about
29 is the engine's and other mods'; WoobleView's own code about 3 KB (fitStep's other closures,
`backs`, `fitSolve`'s memo key), the field's under 0.5.

**Per-frame work** (2026-12-29, measured with the JIT off, as a handheld may run it):
- `place()` keeps each record's answer (`self.placeKept`, weak-keyed) for as long as nothing it
  reads has moved: `self.placeMoved()` bumps `placeEpoch` wherever the fit, the giants, the turn,
  the doubles or the world's scene change (prefit, endPass, setGiant, giantsOff, setTurn,
  setDouble, the composites around fitStep, endFrame). `hd.placeCheck = true` (dev) works each
  answer out again and counts `stats.placeStale` (0 of 5,120 in a wild battle). In the swoop's
  profile, place 778 -> 171 samples.
- A draw or rectangle on a pass puts its rectangle through the transform once
  (`canvasRect(real, x, y, w, h)`, module level: the constructor is at Lua's 200 locals);
  the scene-cover check (`coversScene(..., onCanvas)`), the straddle, the HP box's bounds, the
  intro's bars and the field wash share it. The HP boxes fill their placeholder ink a pixel at a
  time, so this ran hundreds of times a frame. `sceneFit()` is read once a draw (`fitScene`).
  The draw wrapper 4,612 -> 3,088 samples over 160 landed frames.
- A new layer is cleared where it is drawn into next (`openLayer` with `drawing`): no switch back
  to the old canvas and over again. Canvas switches a frame 21 -> 17 in the swoop, 24 -> 19
  landed (with the halving below).

**Safety.** Every engine hook calls into this mod under `pcall`. An error goes to
`hd.fail(err)`: it is logged with its count ("failure n of 3"), any pass in flight is flattened
back into its canvas, and nothing is captured for `hd.retryAfter` (2 s); then `hd.recover`
(each `endFrame`, `beginPass`, `beginDirect` and `hd.down()`) captures again. The
`hd.maxFailures`-th (3) turns it off until a restart (`stats().failed`, `stats().failures`).
While it is down the exports report it off (`isActive`, `enabled`, `fitEnabled`: `hd.down()`),
so a sprite mod draws its own plain sprites, not the stand-ins it leaves for this mod (a big
back's close-up in the 64-px box, drawn by the game it looked several times too large), and
Gold's draw wrappers (`hd.down()`) leave the battle to the game. Before, the first error was
for the whole session and the exports kept saying on. `hd.canCapture()` is false when the
engine presents without the Renderer (`Display.planesBroken`, its Android fallback), since a
captured pass would never be composited there.

If `BattleChrome.drawTerrain`, `BattleChrome.terrain` or `BallOpen.draw` is missing,
`fit.available` is false and the option does nothing. The HD sprites are unaffected.

## Battle text box (Gen 3: `src/bar.lua`)

Every Gen 3 game, option `battle_textbox` (`hd.barEnabled`, default on), with a battle pass
(Battle HD on), and on the screens that draw the battle's text box without a battle's UI: a
catch's Pokedex page and nickname prompt (the battle pass's `Ui._caughtDexScene` branch), an
evolution (`evolution_scene.lua`) and an egg hatching (`egg_hatch.lua`), both screen passes.

- **The bar:** canvas rows 124 to 160 (`Bar.TOP`, `Bar.BOTTOM`: 36 rows, three quarters of
  the cart's 48 from row 112), across the view's whole width. Panels by panel mode: `none`
  one message panel; `menu` the message panel to the action menu's; `moves` two menu panels.
  The menus' panel starts at the cart's frame column (`Bar.LAYOUT[...].split`: Emerald 120 /
  160, Ruby and Sapphire 136 / 176, FireRed and LeafGreen 120 / 156) moved right with the UI's
  right margin, so it keeps its width and ends on the screen's right edge (`Bar.splitX`).
- **The look:** `Bar.pixel` (signed distances, straight alpha): a frame (gradient, a light
  rim at its top), a line inside it, the panel (gradient, an inner shadow under its top), a
  soft shadow cast up onto the scene. Hoenn's message: red frame, grey line, teal panel; its
  menus: purple-grey frame, light line, white panel. Kanto's (`LAYOUT.frlg.kinds`: `frlgMessage`,
  `frlgMenu`, sampled off the cart): gold frame (cead4a), pale line, deep blue panel (29526b);
  violet frame (6b5a73 to 4a3a73), pale line, white panel. The cart's colours, Emerald 3DS's HD
  text box's layering. Ends on the screen's edge are rounded, ends where two panels join square and
  thinner. Each panel is drawn from three cached pieces per scale: its left end, one middle
  column stretched, its right end (the left one mirrored); `Bar.reset` drops them.
- **Made ahead (`Bar.ahead`, `Engine.barTick`, 2026-12-30):** the pieces are painted a pixel at a time
  in Lua. Made when first drawn, the action menu's four cost its first frame 44 to 60 ms (1280x720,
  JIT off), just as the player's Pokemon had come out. Now each frame's end makes `Bar.AHEAD_SEC`
  (1.5 ms) of them, from before any battle, at the scale a battle would have (`Bar.scaleFor`: the
  composite's UI scale worked out from `Renderer:frameRects`), or the one the bar is drawn at while
  it is up. A piece wanted sooner is finished on the spot.
- **`hd.paint(fn, a, hide, runTo)`:** an item the composite runs at the screen's resolution in
  the pass's order (over the UI drawn before it, under what comes after), told where the UI is
  (`x, y, sx, sy`), the view's sides (`l, r`) and the UI's margins (`extraL, extraR`). `hide`
  (row 112): the UI's layers before it are cut off there, as the cart's text box hid them (the
  bottom of the player's HP box art). `runTo` (`Bar.TOP`): on a card-UI pass, the picture's row
  above `hide` runs on down to it across the view (the cart's black rows 112 to 124 under an
  evolution's starburst). A flattened pass calls it at 1x.
- **Card screens (`hd.cardUi()`):** a pass with no `ui` seam that draws the battle's panel
  (`hasUI` false: the caught-dex scene, an evolution, a hatching) is marked card-UI, and
  `hd.paint` / `hd.bar` take it as UI. With Fill Screen it goes through `compositeCard` (the
  picture fitted, the rest blurred): its paint and bar layers are drawn in order (`cardBar`,
  over a kept `cardState`, no closures), across the whole view at the picture's rows, the rim's
  feather (`cardRim`) drawn once just before the bar, which runs on past the picture's sides
  unfaded. A paint or bar layer before a draw that covered the whole UI (`cur.coverAt`, set
  with `uiCovers`: the Pokedex registration page over the battle) is left out, else its ends
  showed beside that page. The panel's own text window is closed straight away on these
  passes: their only text in the bar is the message (its own window), and the catch's YES / NO
  drawn after the panel stays where it is.
- **`hd.bar(spec)`:** what the pass draws until `hd.bar(nil)` goes into layers marked with
  `spec` (`top, bottom, dy, split`). The composite blits such a layer `dy` rows down (Emerald
  4, Ruby and Sapphire 6: the two lines centred in the bar), clipped to the bar's rows; left
  of `split` moved left with the UI's left margin, the rest right with its right one. So the
  game's own text and cursors land in the bar whichever font or printer drew them.
- **The seams (`Gen3.wrapBar`):** `BattleChrome.drawPanel` paints the bar instead and opens
  the text window; `BattleChrome.drawMenuFrames` is skipped under it; `Ui.voiceoverDim` (called
  right after the menus in `Ui.draw`) closes the window; `Message.draw` (the battle's message,
  drawn after the battle) gets a window of its own; Ruby / Sapphire's red cursor
  (`rs.menu_cursor.draw`) is widened `Bar.CURSOR_PAD` px left, off its text. Each battle frame
  (`Gen3.barFrame`) the trainer's back is pinned to the bar's top and the fit's text-box rect
  (`fit.ui.text`) starts there, else at 112.
- **Standing down:** nothing is painted while `Ui.bottomUIVisible()` is false (Kanto Gear's
  GEAR / FULL GEAR take the battle's menus to their own screen; its hook hides them), and the
  battle's message is then not drawn either (every Gen 3 game, Oak's voiceover excepted), so
  no text is left floating over the scene. Without a battle pass the game's own boxes draw.
- **The player's HP boxes lowered:** while `Ui.bottomUIVisible()` is false and
  `Ui.statusHUDVisible()` is not (GEAR, not FULL GEAR; Battle HD on, any Gen 3 game), each
  battle frame (`noteDrop` in `Gen3.prepare`) sets `Gen3.boxDrop`: whole rows that put the
  boxes' bottom level with the player's Pokémon's feet: `fit.playerFeetUI`, which each
  composite works out (UI canvas rows) from the bottom of the art (`spec.art[4]`, else the
  frame's) of each player battler where it rests (`cur.prefit`), at the frame's zoom, scale
  and side drop, the lowest of the two in a double battle (nil with none out: no drop). Never
  above where the game draws them, nor lower than `Gen3.BOX_MARGIN` (2) rows above the
  screen's bottom (`fit.screenBottomUI`) or `Gen3.BOX_LOW` (158), so a giant's feet below the
  screen leave the box on it. `Healthbox.draw` for battlers 0 and 2 is drawn translated by
  it (inside the box wrapper, so other mods' badges move too), the player's party ball row
  (`BattleChrome.drawPartyBar`, not the opponent's) with it, and the fit's player box rect
  (`fit.ui.player`) moves down by the same rows. A canvas-row move, so the stacked and the
  wide layouts both show it.
- **Driver:** `tests/drivers/portrait_battle.lua` with `HD_BAR=1` shoots the first message, the
  menu and the move menu; `HD_PLAYER` / `HD_ENEMY=SPECIES_X:level` the battlers; `HD_FILLOFF=1`
  Fill Screen off; `HD_HIDEBOTTOM=1` the bottom UI hidden as Kanto Gear hides it.
  `tests/drivers/bar_screens.lua` shoots every place the bar shows in one run, on any Gen 3
  game: a wild battle's command and move menus, a Master Ball catch (its Gotcha, the Pokedex
  registration, the Pokedex page, the nickname prompt) and an evolution (`HD_FILL=off`,
  `HD_SIZE=WxH`).

## Battle Scene (Gen 3)

**Battle Scene: 3D** (`battle_scene`, saved as `overworld`; `Engine.Scene`, `hd.scene`) puts a
battle in a 3D world in place of its wallpaper and pads: SuperVoxel69's or Papermon's while one is
on (above), or one a mod registered for the battle's terrain (`registerBattleWorld`, under API).
WoobleView has no world of its own: with none of those, the wallpaper. It needs Battle Fit (it rides
the battle pass) and is Gen 3 only. Up to 0.22 WoobleView built one itself (terrain, buildings,
trees and rooms read off the player's cartridge); its code and guide are at tag `v0.22.0-beta.3`.

**HP box hooks** (`hd.boxBegin(id, ox, oy)` / `hd.boxEnd()` in `src/hd.lua`; Gen 3's adapter
wraps `Healthbox.draw` with them, outermost, re-wrapping whenever another mod wraps it later, so
Wooble Dex's badges or Facets' box pictures drawn with a box fall inside). `id` is the battler
(singles: 1 the foe's, 0 the player's), `ox, oy` the game's slide-in and bounce. They do nothing
unless `hd.boxLayers` is set; nothing sets it yet. Set, each box draws in a layer of its own
(`item.box`) with its drawn bounds kept in `cur.boxes[id]`, so a composite could move a box
whole. (A first 3D placement built on them, fixed corners with the Pokémon packed around the
boxes, was dropped in 2026-11; it is kept in a git stash, "hp-boxes: 3D custom positioning".)

**World scale** (`worldSize` in `src/hd.lua`): when a pass draws the world (`hd.world` sets
`cur.world`; the composite and `endPass` copy it to `hd.worldScene`), each species tag with a
`height` stands in it at the world's scale in place of its own size (`ownSize`). All of it, and
everything below that fits the battle round those sizes (the soft ceilings, the zoom in, the
step outward, the foe's HP box over the heads, the doubles' rules, the scaled shadows), is
behind `tuned()` (`hd.worldTuned`): the world drawn and `fit.worldSizes` on, the **3D Sizing**
option (`scene_sizes`, main.lua: Off / Minimal / Medium / Accurate, `fit.sizeMode` the last three;
a saved true / false of the old toggle reads as Medium / Off and is rewritten so by
`src/upgrade.lua` once a game runs). Off, the world's battlers are drawn and framed as outside it
(`ownSize`, `fitSolve`, the camera's fit across the scene's edges); the sides still stand on
their ground (no side shift or drop: those are for the classic platforms):

- `k = height / Scene.METRES_PER_TILE (1) * pxPerTile / artPx`. `height` is the real height of
  the tag's art box (feet row to the top of the art over its animation; WoobleSpritePack measures
  it per sprite, a back's corrected for its own animation), eased under a soft ceiling:
  true to size up to `fit.heightKnee` (3 m), a taller one at `knee + (max - knee) * (1 -
  e^-((h - knee) / (max - knee)))` toward `fit.heightMax` (5 m; a foe's `fit.heightMaxFoe`,
  4.5 m), so the taller stays the taller (Groudon 3.5 m drawn 3.4, Steelix 9.2 m and Wailord
  14.5 m just under 5). Tuned at half a metre a tile as 1.5, 2.5, 2.25 and 3 m (width); back at
  a metre a tile they were doubled, or the giants came out half as tall. Hard caps came first
  (Raging Bolt's 5.2 m, 3 m, then 2.5 m, at half a metre a tile):
  a player's Wailord filled the screen, and a hard cap drew every giant the same height; then
  at `fit.widthMax` (6 m) across:
  the art box's width in metres at that height (`height * artW / artH`), a wider one's height
  scaled down to fit it, so a wide giant (Wailord) shrinks and a tall, thin one (Steelix) keeps
  its height. Both before the indoor ceiling. A metre a tile: half a metre was tried in
  2026-11 (Pokemon looked small against the houses and trees at a metre), but a 2 m Pokemon
  then stood as tall as a house, the player's, nearer the camera, taller. `artPx = hpy - art[2]`.
  `pxPerTile = Scene.groundScale(scene, X, Y)`: `Camera.F` over the depth of the ground under the
  feet's canvas point on the settled pose `s.to` (33.8 at the foe's feet, 44.7 at the player's).
  Perspective comes from the depth, not `nearScale`; `sizeCurve`, `sizeFloor`, `minShare` are not
  used.
- **3D Sizing's choices** (`fit.sizeMode`; singles only, a double's four as Medium):
  - *Medium* (`"medium"`, the default): everything here.
  - *Minimal* (`"minimal"`): Medium's final scale, its floors' raise included, as metres where it
    stands (`k / perM`, `perM = ppt / (METRES_PER_TILE * artPx)`), drawn toward
    `fit.minimalMid` (1 m) by `mid * (h / mid) ^ fit.minimalPow` (0.75). Applied after the
    floors: before them, Medium's floors lifted a small one past its curve, so a Capsakid stayed
    as it was while the Dewott beside it grew. `e.lift` (the raise the zoom-in leaves out) is
    Medium's, curved alike. Pikachu by Wailord drawn as 0.70 m and 3.0 m (Medium 0.62 / 4.34),
    Capsakid by Dewott 0.58 / 0.87, Zigzagoon by Blaziken 0.62 / 1.62.
  - *Accurate* (`"accurate"`): the tag's height as it is (WoobleSpritePack's measured art height,
    the same dataset as WoobleDex's `artHeightOf(...).art`: Wailord 6.36 m): no soft ceiling, no
    width cap, no share of the tallest or wide raise, only `fit.worldMinAccurate` (4%) of the
    battle's height; the camera's furthest view (`e.most`) and a room's ceiling still hold it.
    Pikachu by Wailord: the camera at `zMin` (0.4), Wailord 6.35 m, Pikachu its 0.4.
- The smallest: its art's longest side (height or width of the art box: a flat Wishiwashi
  counts its width) at least `fit.worldMin` (0.1) of the battle's 160 rows, and at least
  `fit.worldShare` (0.2) of the art height of the tallest on the field (`e.px`, canvas px
  before the zoom, after the caps, of the entries for `hd.pair`'s two), both before the zoom
  (`k >= max(worldMin * 160, worldShare * tallest) / side`; `e.raised`). Above it, true to
  scale; the largest limit wins over it. Until 2026-11 `worldMin` was taken after the zoom
  (`/ fit.z`), so it grew as the camera pulled out for a giant: a wide screen pulls out for a
  foe's Wailord (0.49) and an upright one, with room above, does not (1.0), so a Pikachu beside
  it was drawn smaller on the upright screen (0.39 against 0.48). `worldShare` matches what the
  wide screen drew (the small one's art 14-16% of the giant's for Wailord, Groudon and Steelix
  pairs) on any screen. At 12% after the zoom a Pikachu beside a Wailord stood half a tree tall
  and Wishiwashi as big as one. Raised from 0.07 / 0.155 (2026-11-20): on an AYN Thor (a 6"
  1920x1080 screen) a Capsakid before a Dewott stood 75 px of 1080; with these and the small
  foe's zoom-in below, about 1.8 times that.
- A wide one (its art box wider than tall): both floors times its width over its height, at
  most `fit.wideFloor` (1.4; `e.widen`). By its length alone a long, low Zigzagoon (1.38 to 1)
  stood a quarter of a Blaziken's height on an upright phone and read as lost; with it, 27-38%
  bigger beside a Pupitar, Manectric or Blaziken. A tall or round one is unchanged.
- Wide ones step outward (singles; `fit.wideLine`, 0.4): after the camera has eased, a side
  whose art (its own, not the platforms) reaches past the line is shifted toward its own edge,
  partly off the screen: the player's art's right edge no further right than 40% of the screen's
  width (`viewL`/`viewR`) from its left, the foe's left edge no further left than 40% from its
  right. It is the side shift (`fit.shift.player` / `enemy`, canvas px before the zoom), so the
  shadow and the engine's battler coordinates follow it. The camera is fitted to where the
  battlers rest, unshifted, so it never pulls back for the step. Never so far that less than
  `fit.wideKeep` (0.5) of the art's width stays on the screen: the player's art's point half its
  width in from its right edge stays on the screen's left edge, the foe's likewise on the right,
  so a giant still shows half of itself and may then reach past the line. Since 2026-11 the line
  is 0.45 and the share kept 0.6 (`wideKeep`): the point 60% of the art in from its inner edge
  stays on the screen. Not in double battles.
- Outside the 3D world (and in its doubles' own sizes, before `doublesOwnSize` returned the
  size as it is) `ownSize` measures a battler's room as it rests (`fillScale` with the draw's
  scale 1): coming out of its ball the game draws it small, its room in those pixels larger,
  and it grew to its full size, then shrank.
- In singles the camera's fit across (`across` in `fitStep`) leaves each side's outer edge
  (the player's left, the foe's right) to the step outward, which keeps most of it on the
  screen: fitting a wide one's whole width pulled the camera back only for the step to put it
  half off the screen again (a player's Wailord at zoom 0.40).
- **Small ones zoomed in** (`fitStep`, the 3D world): when the world zoom target is 1 (no
  battler needs the camera back), it comes in toward the tallest art (each `heads` entry's
  feet row less its top, at zoom 1) standing `fit.smallFill` (0.3) of the battle's height (the
  screen's top, `topLimit`, to the text box's line), up to `fit.zMax` (2.5): the largest zoom,
  in steps of 0.01, at which every art top stays on the screen and under the foe's HP box
  where it is under its columns, every art lies wholly inside the screen's sides (the step
  outward only ever moves one out, so coming in it may not lean on it: a foe went off the
  screen's right), and `fit.zoomInShow` (0.75) of each player's art shows above the text box's
  line (the zoom is about the focus row, which a filled screen's text box is not on: zoomed in,
  a back sank under it). The camera rises as it comes in (`et`, the rise past `fitLift`, by
  the lowest player's feet row past the focus row times `z - 1`), so the player's feet stay
  on the row they stand on at zoom 1 and a back grows upward: a back's feet stand below the
  focus row, and zoomed about it they sank under the text box (Pikachu half hidden at 1.85). Eased in as any zoom
  in (after `holdFrames`). `stats.zoomIn` is the target when past 1. A small foe before a
  bigger Pokemon of the player's brings it in too, gently: toward the foe's art (the `enemy`
  heads) standing `fit.smallFoe` (0.17) of that height, up to `fit.zFoeMax` (1.4), the larger
  of the two targets, within the same bounds (a Capsakid before a Dewott: 1.35 wide, 1.39
  upright). Both targets measure each Pokemon's art at its size before the floors raised it
  (`e.lift`, its raised scale over its own): measured after, a floor raised 15% had the camera
  come in 11% less, a Capsakid foe the same on a wide screen (0.458 to 0.468 of its scale at
  zoom 1) and only the Dewott behind it smaller.
- A giant pulls the camera back a little further: a world zoom target under 1 is multiplied by
  `fit.bigPull` (0.9), as far as `zMin`.
- **Double battles at the sprite mod's own sizes** (`fit.doublesOwnSize`, on): in the 3D
  world a double battle's four are drawn at their tag's own `scale`, never shrunk (`ownSize`
  returns it as it is; they may overlap a little), with no world scale (`worldSize` is not
  asked), no spread (`spreadTarget` 1), and the HP boxes where the game puts them (`headBox`
  off). The camera stands at zoom 1 with no rise, pulled back (`fitStep`, by `zStep`, as far as
  `zMin`) only as far as shows every reported battler's art whole: its top under the screen's
  top (`topLimit`), its sides inside the screen's; never in. Until 2026-11 it never moved, and
  a wide screen cut the top foe's head (Steelix, Rayquaza).
  The world's sizes squeezed a double's giants hardest (a wide Wailord to its spot's width), so
  Wailord and Steelix stood barely bigger than Seedot and Lotad; the sprite mod's sizes show the
  differences. The rules below apply with it off.
- **Double battles (world sizes, `doublesOwnSize` off):** the soft ceiling from `fit.heightKneeDouble` (2 m) toward
  `fit.heightMaxDouble` (5 m; the metre width cap `widthMax` is not used; a hard 1.5 m cap,
  tried first, drew everything from Blaziken to Wailord the same height), and each no wider
  than its spot: `fit.doubleSpots` (Gen 3's battler columns 32, 90, 152, 200, canvas px),
  spread apart about the focus column by `fit.spread` (below), split halfway between
  neighbours less `fit.spotGap` (2),
  its art's left and right of its feet each held inside (`k <= room / part`), the outer sides
  left to the screen (`e.most`). The spot is the one nearest the column it rests on, from the
  engine's report (`hd.prefit`, its record's `rest`: `e.restX`), else where it is drawn. The
  cap wins over the smallest's minimum.
- **The doubles spread** (`fit.spread`): each column moved to `fx + (x - fx) * spread`, the
  battler drawn there (`hd.spreadDx(x, spec)` added to its side shift), and the engine's
  coordinates for it with it (`Engine.shiftCoords` moves `AnimCoords.DOUBLES[id]` by
  `hd.spreadDx(home x)`, so a move lands on it). The recorded draw is put back on its unspread
  column (`cur.spread`, the spread the coordinates were moved by this frame, taken off the
  column drawn nearest), as the side shift is. Its target (`fit.spreadTarget`) is set when the
  HP boxes are placed (a battle starts, a new Pokémon comes out): as far as keeps the outer
  two's feet `fit.spreadEdge` (20) canvas px inside the screen (`viewL`/`viewR`) at zoom 1,
  between 1 and `fit.spreadMax` (1.6) (taken at the camera's target zoom, the bigger sizes it
  allowed pulled the camera back, which allowed a wider spread: an upright screen's doubles
  ended at the furthest zoom); eased `fit.spreadEase` (0.1) of the
  way a frame, so the sizes it allows grow smoothly. Held otherwise: the zoom it allows never
  feeds back into it. Each Pokemon's shadow moves with it.
- **The foe's HP box over the heads** (`fit.headBox`: Fill Screen, the 3D world; both foes'
  boxes in a double battle, `fit.ui.enemy` being their group): the
  top band (`dyTop`, UI px) moves so the box's bottom (`fit.boxBottom`, UI px) sits
  `fit.headGap` (2) above the highest art top, the foe's or the player's, at the camera's
  target (`fit.target`), no lower than `headGap` above the player's HP box and no higher than
  its own height plus `headMargin` (2) under the screen's top (`fit.screenTopUI`). The camera
  makes room for it only for the heads under its columns (`heads`, each battler's art across
  where its side shift puts it, at each zoom tried): `fitStep` steps the world zoom target back
  by `zStep` until every such art top is under the box's line plus `headGap` (`uiY`), or under
  the room it needs (the box's height plus `headMargin`) before it is placed. A head beside the
  box (a foe's, on the right) needs no room, and the box may sit beside it: with every head
  counted, a double battle's two stacked boxes over its high-standing foes pulled the camera
  all the way back (zoom 0.40 for Pikachu and Zigzagoon against Seedot and Lotad). Placed in `fitStep` when a battle starts, when a new Pokémon comes out (a
  battler the engine reports, `cur.prefit`, with a Pokémon other than the one remembered for it
  in `fit.boxKey.mons`, which a faint leaves as it is; in singles also `hd.pair`: `sameMon`), or
  when the screen changes (`fit.boxKey.screen`); otherwise held,
  so a faint or the end of the battle moves nothing, and the camera never comes in under it.
  Eased `boxEase` (0.25) of the way a frame (`fit.boxDy`). The band is drawn moved down as well
  as up (`banded` allows `dyTop > 0` here).
- Indoors (the scene's `indoor`: a room or a cave) a ceiling: an art height over
  `fit.indoorKnee` (2 m) eases toward `fit.indoorCeiling` (3 m),
  `knee + (ceiling - knee) * (1 - exp(-(h - knee) / (ceiling - knee)))` (Gyarados 3.2 m stands
  2.7, Wailord 6.4 stands 3.0), so the camera need not pull back past a gym's or a cabin's walls
  for a giant. Under the knee, true to scale. `e.height` is the height it was sized by.
- Measured where it rests: per battler (`worldMons`, keyed by side and `sameMon`, cleared when a
  battle starts), again at each draw until one at the game's own scale 1 (the send-out grow,
  `rec.sx` 0.16, is measured again), then kept (a lunge or jump never changes it). Two of one
  species on one side of a double battle share one.
- The largest: `k` at most what puts its art inside the view at `zMin` about the focus, from
  where its feet stand (the screen's top, `fit.topY`; the scene's edges `fit.viewL` / `viewR`,
  set by the composite from `sceneBox`). `e.limited` marks one held to it.
- The camera alone makes room: `fitStep` makes no side shift, no slide inward and no player drop,
  and `playerDrop` / `backRaise` return 0, so each side stays on its ground and `Engine.shiftCoords`
  hands the game unshifted coordinates (move effects land on the sprites). `fitSolve` keeps only
  its on-screen test (a back may stand under the HP boxes, as the cart's do), and the zoom also
  fits each side's art between the scene's edges (`across`). Never zoomed in past 1.
- The scene's shadows (`Scene.SHADOW`, radii) are scaled about their middle to the side's body
  width at its size (`hd.worldShadow[side]`, the stage item's draw), each drawn as
  much as its Pokemon is out (`Scene.shades`, off the engine's `Anim._present` and the trainers; faded
  over `Scene.SHADE_SEC`): none left by one that fainted, was recalled or caught, or dived. `hd.shadowAt` puts them: the
  player's at its feet (its tag's pivot, a whole back's below the cart's cut row), a foe's as far
  under its feet as the game has its species hover (`hd.prefit`'s `air`), a double battle's one
  under each Pokemon out.
- Tests: `tests/hd_test.lua` "World scale" (a fake `hd.scene` with `groundScale`),
  `tests/scene_test.lua` (`groundScale` at the feet).

Modules in `src/scene/`, loaded by `main.lua` and handed to `init.lua`:

- `init.lua`: `Scene.forBattle(st, key)` makes a battle's scene once per battle state (`built[st]`):
  a registered world's (`buildWorld`) or, for another mod's world, where the battle stands on the map
  (`build`: `spot`, `stage`, the camera's poses `from` and `to`, the shadows; no meshes).
- `cells.lua`: a 61x65 window of cells round the spot (`Map.worldMidAt` for the metatile; collision
  and behaviour through the cell's own map: the primary layout, a connection found as `fromDir`
  finds it, `Map.world`). Kinds: floor, grass, sand, water, blocked (`CollPermissions.isWall`), void
  (off every map indoors), by Emerald 3DS's `KindOf`: grass is the game's tall or long grass
  (Kanto's also the Cycling Road's 0xD1, pokefirered's own test; in Hoenn 0xD1 is the bumpy slope),
  sand is sand or deep sand, shallow water plain. Each column's run of blocked cells stands up on
  its southern edge, at most 6 high.
- `camera.lua`: the camera in the battle canvas's own pixels (35 degree vertical field over 160
  rows, target on the canvas centre), so the world meets the battle's sprites through whatever
  mapping puts the canvas on the screen. The stage pose (30 degrees, 7 tiles) is adapted
  from Emerald 3DS.
- **The opening** is the game's own: the camera is at rest from the battle's first frame, the
  game's black bars (win0) part over the still world, the battlers and their shadows slide in.
  `Scene.step` sets `s.landed` once they have; the Battle Camera waits for it, and the engine's
  warm queue is held meanwhile (`Scene.noteOpening`, `Scene.opening`). Up to v0.22.0-beta.3 the
  camera swooped down from the field's view: the world redrawn each frame, in Papermon's a dozen
  frames of 40-95 ms an opening (1280x720, JIT off), none since.
- `spots.lua` (`assets/scene/spots_<game>.bin`): the battle spots, worked out ahead per layout. A
  battle stands at the spot of its class (`land`, `fish`, `surf`, `double`; a double battle with none
  takes `land`) nearest the player, however far.
  - **The file:** zlib'd text, numbers only; its header comment gives the format. `H` marks a spot
    SuperVoxel69's world hides a Pokemon at (last choice, and the wallpaper there); `P` one on much
    worse ground than its map's best (grass, clutter), outdoors counted as `Spots.ROAM` (30) cells
    further off; `M` (alone or after either) one Papermon's scenery hides a Pokemon at, for battles
    in its world only (`Scene.paperOn`, `Spots.isHidden`; there `H` doesn't count): the next spot, or
    the wallpaper; an `A` line names the layout a map shares with another. LeafGreen reads FireRed's,
    Sapphire Ruby's.
  - **`Scene.spotNow(st)`** finds it (class off the player's cell and the one ahead, `wantOf`; the
    layout by `layoutName`, `Scene.REDRAWN` for Shoal Cave at high tide). It is kept as long as the
    window's hash (`Spots.hash`) matches or both sides' feet still stand on open ground (`stands`);
    `hd.stats.sceneSpot` says which.
  - **They were made** with the tools at tag `v0.22.0-beta.3`: `tests/drivers/stage_table.lua`
    (`STAGE_MODE=spots`), `tests/drivers/sv69_cover.lua` (how much of each Pokemon SuperVoxel69's
    world hides at every candidate) and `tools/spots_pick.py`, whose headers say how; the `A` lines
    were added after, and the `M`s by eye, from pictures of every FireRed spot in Papermon 1.15.2
    (its views give no depth to measure). Those tools need that version's 3D models, so work in a checkout of the tag.
- `stage.lua`: where no spot is known (diving, a map a mod added or changed), Emerald 3DS's stage
  search off the map's collision: 13x13 targets scored on what each side's feet stand on, cards in
  front of a sprite and void on screen. Ours on top: a strict check (`Stage.tier`) ranks the
  targets before the score does. **3, fair:** both feet on a cell they could stand on (in the map,
  not blocked, the battle's kind: water for a water battle, dry ground else), the camera seeing both
  sprites (rays through each one's middle, lower quarter and feet cross no card), nothing standing on
  the line between the two. **2:** seen, something between them. **1:** feet fair, the view blocked.
  **0:** the feet are not fair. Below tier 2 a target also pays `W.hidden` for each side's share
  hidden from its feet up (`Stage.hiddenShare`). A double battle (`opts.spots`,
  `Scene.DOUBLE_SPOTS`) checks its four where they stand. With nothing fair within `REACH`, rings out
  to `Stage.FAR` take the nearest ring with a fair target whose view stays inside the window
  (`inWindow`). A best score under `Stage.FLOOR` with no fair target keeps the wallpaper.
- `render.lua`: a registered world's meshes and shader (see `registerBattleWorld` under API).
- `light.lua`: a registered world's light, Emerald 3DS's by the weather (ctr_voxel.c's VoxelLight,
  BaseLightFor, LightMix, SetGrade), the battle's own (`Light.light(weather, state, out)`): the
  grade's sun and shade tints (the shader: a vertex's shade picks t = clamp((shade - 0.62) / 0.38),
  its colour shade x lerp(shade tint, sun tint, t)), the distance haze (from 1.05 eye distances off
  to 0.6 further) and the bloom; `Light.battle` adds the harsh sun and hail's cold light.
- `sunfx.lua`: the bloom (VoxelBloomPrepare/Compose: the picture at a quarter of their 400-wide
  screen keeping what is over 0.85, x4, stretched back and added at the light's strength).
  `bloomPrepare` takes the glow from the world as
  it stands, `bloomCompose` adds it after the blur (their order).
- `battle_weather.lua` (WoobleView's own): the battle's weather in a registered world. `BW.read` takes the engine's `Rules.weather.kind(st.weather)` (RAIN / SUN / SAND / HAIL)
  and WoobleDex's `exports.battle.terrainOf(st)` (main.lua hands it in as `BW.terrainOf`);
  `BW.frame` eases each in and out over `FADE` (1.2 s; a new kind waits for the old one to go),
  kept on the scene (`s.battleWx`, afresh for each battle state). In `hazeFor`: rain and sand
  are drawn as the field's ids (`BW.fieldFor`); sun is `W.SUNNY` plus `Light.battle`'s harsh
  glare; hail is `Light.battle`'s cold light and `Weather.KINDS.hail` (short thick pellets, slower
  than rain). The terrain:
  `light.terrain` / `terrainGlow` (breathing, `BW.glow`), drawn by the world shader as a glow
  round the line between the battlers' feet (`Scene.FEET` cast onto the ground at the pose's
  height, `uTerrainSeg`), within `TERRAIN_RADIUS` tiles of it and about the ground's height.
  The fill takes the ground to the terrain's hue at the ground's own brightness, plus a lift
  toward the colour (`BW.TERRAIN[k].lift`, small for Misty's pale pink so it doesn't whiten);
  a rim (`.rim`, deeper) at `RIM_AT` of the reach, `RIM_WIDTH` half wide (`uTerrainAt.zw`,
  `uTerrainRim`), outlines the patch on ground of its own colour. **Motes** (`BW.motes`, drawn by
  `Render.after` after the weather, depth tested, unwritten): one static mesh per kind
  (`BW.MOTES` / `BW.SHAPES`: leaves, sparks, puffs, rings, named by `.motes`), each mote's
  corners carrying its seeds; the shader picks each life's spot in the patch from them and the
  life's number, rises, sways, spins or grows it and fades it with its life and the glow (its
  fade and breath). Nothing made a frame (kept uniform tables).
- `orbit.lua` (WoobleView's own): the Battle Camera, the 3D battle's view turned by the player
  (the Battle Camera option, `Orbit.enabled`). **Anchors:** each battler's rest canvas foot
  (`Scene.FEET[side]`; in a double battle each id's `AnimCoords.DOUBLES` spot with the 3D spread,
  its row's foot, the sides' singles feet given too as `virtual`, only for the middle) is cast
  onto the stage's ground through `s.to` (`Orbit.foot`, called by src/gen3.lua's
  `Engine.lookStep` at the start of each battle frame, before `shiftCoords`). **The rig:**
  `Orbit.step` turns the whole settled pose about the upright through the middle of the two
  sides' anchors (target `T + (R - I)(T - M)`, exactly `s.to` at yaw 0), yaw within `YAW_MAX`
  (45°), pitch within `PITCH_MIN..PITCH_MAX` (10°-75°), eased (`EASE`), snapped to rest within
  `SNAP`; then projects each anchor (`f.u, f.v`, and `f.r`: its rest depth over its depth now).
  `look.on` is false at rest, and then nothing anywhere differs from no camera at all. **Input:**
  the right stick polled (`Orbit.readPad`: every gamepad's `rightx` / `righty`, the largest;
  `DEADZONE`, `RATE` radians a second; R3's press edge recentres; the Camera Invert option,
  `Orbit.invertX` / `invertY`, negates the stick's and the drag's yaw / pitch), never consumed, so
  `input.gamepad` stays unwrapped and a CONTROLS binding of `rightstick_*` still works; and a
  right-mouse drag through `input.pointer` (main.lua; `Orbit.pointer`, claimed only within
  0.25 s of a frame that let the camera turn, `Orbit.liveAt`; a right double-click recentres).
  **Touch:** a finger's events (`source == "touch"`; the engine gives an on-screen control's to
  the pad, never to mods) go to `Orbit.touch`. A press is never claimed: main.lua hands it down
  the chain first and follows it only if nothing took it (`taken`), the camera live and the
  press clear of the controls by `TOUCH_BUFFER` (0.07 of the window's shorter side) through
  `Orbit.nearControls` = `Engine.nearTouchControls` (src/engine.lua: `TouchControls:hitTest` at
  the point and on two rings round it, so a skin's controls too; in portrait with the engine's
  own buttons, also from that margin above their deck's top down, `Engine.usableRows`). Past
  `TOUCH_SLOP` (0.02) it is a drag, its whole travel taken, its moves and release claimed:
  `TOUCH_TURN` (90�) per shorter side, yaw and pitch as the mouse's, Camera Invert alike. Two
  followed fingers pinch: the spread's log ratio counted as wheel notches. A tap is never
  claimed; two within `DOUBLE_CLICK` and `TAP_REACH` recentre.
  **On screen:** `inside` keeps the boxes within `Orbit.columns` when set (src/gen3.lua, each
  frame: `fit.viewL..viewR` less `fit.margin`, at `fit.z` about the focus - an upright screen
  filled shows about 52-188 of the 240 at 1.75), else `VIEW`'s 0-240, a box out of them at rest
  allowed as far as it stood. And the turn never reaches Battle Fit's zoom: `fitStep` fits the
  singles' widths with `wideStep(true)` (the giants' step alone), the drawn step easing out by
  `look.still` as ever. Fitted to the unstepped widths, an upright screen's fill (`grow`) and
  zoom fed each other: a smaller zoom narrowed the art's span, which let the scene grow, which
  narrowed the columns, the zoom 1.75 -> 0.79 at the first turn and 0.40 by the fourth, held
  there after a recentre, so zooming in drew the battlers smaller.
  **Zoom:** the mouse wheel (`input.wheel`, `Orbit.wheel`: claimed over a live 3D battle, so the
  window's own zoom, the chain's last step, does not run) and the left stick's up and down
  (`ZOOM_RATE`, counted as wheel notches) set `look.zoom` (`ZOOM_MIN..ZOOM_MAX` times the
  distance `Orbit.fit` keeps them in view at; `Orbit.dolly`: out no farther than `FAR`, in no
  nearer than keeps `KEEP` of each battler's box in view, a notch past that not saved up).
  Meanwhile `Orbit.gateSticks` (main.lua's `core.update`) takes the left stick's default up and
  down (`input.effectiveStickBindings`: `leftstick_up/down`, `lsup/lsdown`) off the game's menus
  and gives them back after; a press already made is released by its source, a stick the player
  bound in CONTROLS (`padBindings`) is untouched, `input.gamepad` stays unwrapped. The drivers skip
  `core.update`: checked in `scene_test`. Only after the
  opening (`s.landed`), with the battlers drawn by a sprite mod (`hd.pair` has a side; the
  game's own low-res battlers cannot move) and not while OmniUI has the battle (it does while
  OmniUI only lays its UI over it: `Engine.omniOver`). **Kept in
  view:** `Orbit.fit` bisects the dolly (1..`DOLLY_MAX` times the distance) until every battler's
  box (its body as last drawn, kept on its anchor by hd's composite, `f.body`; else
  `Scene.SPRITES` moved to its foot) lies inside the canvas over the text box (`VIEW`) or no
  further out than it stood at rest. `Orbit.badness` scores a pose: a nearer battler of the other
  side covering more than `OVERLAP` of a farther one's box. A move is taken whole,
  else its turn alone, else its tilt alone, whichever scores no worse than where it is. **Drawn:**
  `Scene.render` draws the world from `look.pose` while `look.on`; the terrain's glow takes the
  projected feet (`look.uv`). hd's composite draws a battler record (not a move animation's copy,
  not a trainer pinned to the text box) through the affine `ox = sx0 + (u + (d - u0) r) ssx`,
  `sx = r ssx` about its anchor (`hd.lookFoot`: its side's, or the nearest of its side's spots in
  a double battle), so every offset the engine gives it (lunges, shakes, the faint, a flyer's
  height, the send-out) moves and scales with it; `noteBattler` gets the same mapping
  (`exports.battlerRect` stays true). The shadows the same way about their middle, their height
  times `sin(pitch) / sin(30°)` (`look.flat`). `shiftCoords` moves `AnimCoords.SINGLES`,
  `Anim.ENEMY_MON` / `PLAYER_MON` and each double spot by the same mapping, so a move's effects
  fly between the battlers where they stand; a double spot's offset only on its shifted state
  (`Engine.doublesY(true)`: moves read it, the battle draws on the column alone, hd takes the
  side shift and spread back off a record). Full-screen effects stay flat. **The wide step
  outward** (fitStep's `wideLine` / `wideKeep`) is the battle canvas's, not the world's: it eases
  out as the view turns (`look.still`, 1 at rest, 0 past `STILL_TURN` / `STILL_ZOOM`) and a giant
  (exports.giant) never takes it (`hd.wideStep`), the zoom then fitting that side's whole width;
  else a stepped battler slid off its spot of the ground. **Giants' room:** instead a giant's
  anchor moves in the world (`Orbit.giant`, from `Engine.lookStep`: `hd.giants`' grow), away from
  the other side along the line between the sides' resting ground (`f.bx, f.bz` the rest, `f.x,
  f.z` where it stands), `GIANT_SPREAD` (1.2) tiles at full growth, eased (`GIANT_EASE`); the
  middle the camera turns about stays the rest's. A push turns `look.on` on at rest too (the
  affine places it, the dolly keeps it in view). **Occlusion:**
  `Render.draw` renders into a readable `depth24` canvas where the GPU has one (`Render.depth`;
  else the old unreadable buffer and no occlusion); `Scene.render` keeps it on the scene
  (`s.depthTex`, its screen rectangle `s.depthAt`, the depth terms `s.depthAB`). hd's composite
  draws each anchored battler record and each shadow into a layer of its own (`hd.occBegin`, only
  its box and as much again round it cleared; its colour, shader and blend as ever), then onto the
  screen through `OCC_GLSL` (`hd.occEnd`): each pixel's world depth `b / (z - a)` from the depth
  texture, left out where it stands nearer than the anchor's view depth (`f.d`) by more than
  `OCC_BIAS` (0.75 tiles: the ground just before the feet never cuts them), faded over
  `OCC_SOFT`. At rest too. Kept tables only
  (the look, its anchors, poses and boxes; loops, no closures).
- `weather.lua`: the weather in the scene (MakeFog/DrawBanks, MakeWeather/DrawWeather and
  voxel_weather.v.pica as a GLSL shader). Rain, sand and ash: 768 streaks or 512 flakes built once,
  each at a fixed place in a box round the camera (24 x 8.5 x 28 tiles for rain), three groups of
  their own speed, wind and size drawn by setting the box's offset (wrapped in the shader) and
  `setDrawRange` to the share the game's weather has come in (`Light.amount`); thinning at the
  box's sides, at the lens and into the haze; white in a bolt. Fog: two 64-tile sheets at 0.30
  and 1.10 tiles over the target's ground, a 128-px coverage texture of four octaves of
  `Light.noise`, moved in whole periods plus the drift so the mist stays on the ground; the
  sandstorm's dust on the same sheets (`SAND_BANKS`). Depth tested, never written, alpha
  blended. The weather is the battle's own (`battle_weather.lua`). While the world blows sand (`Scene.drawsSand(st)`, their
  CtrVoxel_DrawsSand), `src/gen3.lua` wraps the engine's `AnimTasks.REGISTRY.LoadSandstormBackground`
  and takes the BG1 picture off after its first call (their battle_anim_rock.c patch: no
  picture, the blend and the flying sprites kept). The task runs in the update, outside the draw
  pass, so it reads the scene's flag, not `hd.capturing`.
- `screenfx.lua`: the shot (3ds_video.c's VoxelDiorama). Their 400 x 240 screen is the world's
  canvas, its height their 240 rows. The diorama blur: a copy of the canvas at their size (halved,
  then scaled) drawn back over the top 100 and bottom 56 rows half a pixel off each way, fading to
  nothing towards the middle (strength `Scene.blur`, the Scene Blur option).
- `Render.after` runs all of it in their order: sand dust, the terrain's motes, weather
  particles, then bloom prepare, diorama, bloom compose.
- **One draw a pass:** the diorama's taps fill their
  own mesh once a frame (4 vertices a quad from a kept pool, the triangles from a vertex map set
  when the mesh is made) and draw it once: a phone's GPU waits on each draw before the next write.
  `ScreenFx.counts` (tests) counts each pass's writes and draws.
- **One halving:** the bloom and the diorama's copy halve the same picture (a 2x2 average a
  step), so `ScreenFx.halfOf(G, target, w, h, k, stamp)` draws each step once a finish
  (`Render.after`'s `afterStamp`) and `bloomPrepare(..., F, stamp)` and `copy(..., stamp)` both
  take it: two full-window reads and canvas switches fewer a frame. Without a stamp each halves
  on its own, as before.
- **The scene's frame makes no garbage** (2026-11-21; about 8 KB a frame before, with the JIT
  off). Each frame's tables are kept and filled again: `hazeFor`'s light (`Light.light(weather, state, out)`), weather state and fog range; the pose, projection and view rows
  (`Camera.pose`, `screenProjection`, `viewRows` take tables to fill); each pass's vertices (its pool); the shader's grade, and `Render.after`'s options (`afterO`). The shader wrapper copies what it is sent
  (src/hd.lua trackShaders), so a kept table is safe to send. The scene's `req` keeps a module
  once it loads (the sandbox's `require` allocates on every call), and the dev stats' strings
  (`sceneHaze`, `sceneWeather`) are formatted only when their values change.
  Measured with a throwaway driver: the GC stopped over 300 settled frames, `core.update` run by
  hand, and a line hook that charges each rise in `collectgarbage("count")` to the line before it.

### Options and what older versions left (`src/upgrade.lua`)

- **Once a game is up** (`core.update`, main.lua): `Upgrade.options` rewrites a saved value that is
  no choice any more (Battle Scene's `modded` to `overworld`, 3D; 3D Sizing's old true / false),
  through `ManagerState.setOption` with the Gen 3 manager's proxy (`{ save = { options =
  game.options } }`), the engine having no `options:set` for mods.
- **The old 3D cache** (up to 0.22: some 60 MB in `mod_cache/gen3-hd-sprites/`): `Upgrade.step`
  deletes it a few files a frame. `mod.cache` cannot list a folder, so the files' names come from
  each game's record (`state/cache_<game>`: the relief file and the models folder), the building
  names (`assets/old_3d_cache.txt`) and the rooms that folder's `rooms.index` names; the record goes
  last, so a game closed halfway goes on the next time. A cache from before the records existed
  cannot be found and stays.
- **Gen 3 only rows:** `main.lua` defines `options.lua`'s rows with `mod.options:define`, and in
  Gen 1/2 (`Engine.generation() < 3`) it leaves out Battle Scene's (`gen3Only`). The engine sets the game before it loads mods, and
  loads them again for another game. Their stored values stay; reads fall back to the defaults.
- **OPTION shortcut (`src/shortcut.lua`):** wraps `ui.options.rows` to add a `WOOBLEVIEW` row to the
  game's own OPTION screen (all generations). A opens the Mod Manager (Gen 1/2 `Screens.push(game,
  "ManagerState")`, Gen 3 `src.ui.game3.mod_manager`.show) and jumps it to this mod's settings page with
  an empty back stack, so B closes the Manager and returns to OPTION. Same as WoobleSpawns' row.

In `src/gen3.lua`, `fitTerrain` records `hd.world(wallpaper, scene)` and two soft shadows as
stage items instead of the wallpaper and pads; `drawEntry` skips the intro bands. The `"world"`
item is drawn by `hd.composite` (and `compositeCard`) through `hd.sceneRenderer` with the
scene's mapping, in the wallpaper's recorded colour and shader (move dims, flashes); the
recorded transform is the background's shake. `flatten` puts the wallpaper back. The opening
is over once the battlers have slid in (`enemyOx` -240 to 0: `s.landed`).

The battle scene's camera, stage search, light and weather, and the battle text box, are adapted
from Emerald 3DS (CC BY-NC-SA 4.0), which is why WoobleView is
CC BY-NC-SA 4.0 from this version on (LICENSE names what was adapted and how). Keep any further
material taken from it credited there.

## API (`mod.exports`)

```lua
local hd = mod:find("gen3-hd-sprites")
local ex = hd and hd.exports
if ex and ex.isActive() then
  -- an overworld sheet: drawn where it is drawn, 75% of its size, standing on its feet
  ex.tag(sheetImage, { scale = 0.75, anchor = "feet" })
  -- a battle pic: the engine draws the 64x64 `pic`, this draws `frame` of `page` instead
  ex.tag(pic, { texture = page, quad = frame, pivot = { 47, 90 }, lowPivot = { 32, 32 }, scale = 1 })
end
```

| Field | Meaning |
|---|---|
| `scale` | size multiplier, any value (default 1) |
| `anchor = "feet"` | scale about the bottom-centre of the drawn quad |
| `frame` | `{w, h}`, with `anchor = "feet"`: the sheet's frames, stacked in a column. A draw through a whole frame is as without it; one through a piece of a frame (a reflection, which the engine draws cell by cell, or column by column on rippling water) is a part of that frame: it shows the frame grown about the frame's feet, through exactly the rectangle the piece was drawn in, so the pieces meet and nothing shows past where the engine drew (Facets' NPC sheets and their reflections). Check `features.frame` |
| `texture`, `quad` | draw this full-resolution frame in place of the tagged image |
| `pivot` | the point of `texture`/`quad` that stands where the tagged image's `lowPivot` was drawn |
| `lowPivot` | default `{32, 32}`, the engine's battle-pic origin |
| `quadPivots` | `{ [quad] = {x, y, scale} }`: a draw through one of these quads scales about its own quad-local point (and, with `scale`, at its own size; `1` = a slice already drawn at its final size). Read at draw time, so it may grow. Check `features.quadPivots` |
| `filter` | `"nearest"` (default) or `"linear"` |
| `top` | the first row of art in the frame (quad pixels), the highest over the animation: Battle Fit fits the art, not the frame's empty margin (default 0) |
| `side` | `"enemy"` (default) or `"player"`: whose Pokémon the draw is |
| `body` | `{x0, y0, x1, y1}`, side `"player"`: its resting body box (quad pixels). Battle Fit keeps its top at or below the tallest cart back sprite's (y 52) and, when it can, keeps at most 30% of it under the player's HP box and the text box |
| `art` | `{x0, y0, x1, y1}`: the art's box over its whole animation (quad pixels). Battle Fit keeps it in the Pokémon's room (shrinking one too big for it); without it the frame is taken as the art, from `top` down |
| `height` | the real height in metres of the tag's art box (feet to the top of its animation). With it (and a `side`), the 3D world stands it at the world's scale (`worldSize`); the classic backgrounds draw it at its `scale` (shrunk only to fit its room). Check `features.speciesSize` |
| `flip` | `true`: the `texture`/`quad` frame is drawn mirrored about its `pivot` (a stand-in the mod drew mirrored; `lowPivot` is in the stand-in as drawn). Check `features.flip` |
| `shades` | a shader: the stand-in is in the Game Boy's four shades, made by this shader from the frame's colours. The `texture`/`quad` frame is drawn through it and then coloured as the stand-in is: in Gen 1 into a canvas a whole number of times the pass's size, then through the Renderer's blit (its SGB zones); in Gen 2 (a direct pass) 1:1 into a canvas, then drawn under the palette shader in force. Without it a tagged frame under a shader falls back to the stand-in. Check `features.shades` |
| `shadow` | `{ texture, quad?, w, dx, dy }`: a contact shadow the stand-in has baked in under the Pokémon, drawn first: `w` wide, its bottom middle at (`dx`, `dy`) from the `pivot`, all in the frame's pixels, so it takes the frame's final size and `flip`. Not under a part of the pic drawn on its own (a row-by-row move), nor through a shader mapped to the frame. Check `features.shadow` |

Also `untag(image)`, `tagOf(image)` (the spec an image was tagged with, or nil: a mod that
draws a tagged pic outside the battle, field and Pokédex passes can draw the full-resolution
texture itself), `isActive()`, `enabled(pass)` (false while it is down, or steps aside from that
pass: OmniUI), `setEnabled(pass, on)`, `cap(pass)`,
`setCap(pass, n)`, `features` (`{ quadPivots = true, dex = true, battleFit = true, tagOf = true, flip = true, shades = true, uiMap = true, speciesSize = true, shadow = true, frame = true, battlerRect = true, holdHud = true, giant = true, battleWeather = true, barTop = true, battleWorld = true }`),
`fitEnabled()`, `setFit(on)` (the old `"off"` / `"fit"` / `"tall"` still work), `fillEnabled()`, `setFill(on)`,
`sceneEnabled()` / `setScene(on)` (Battle Scene: 3D), `realSizes()` / `setRealSizes(on)` (Real
Sizes: `fit.worldSizes`), `sizeMode()` / `setSizeMode(m)` (3D Sizing's choice: `"off"`, `"minimal"`,
`"medium"`, `"accurate"`), `sceneZoom()` (the battle scene's zoom this
frame; 1 = none) and `stats()` (`splits`, `composites`, `flattened`, `overCap`, `zoom`,
`zoomTarget`, `lift`, `extraLift`, `hiddenEnemyUI`, `hiddenOwnUI`, `backTop`, `shiftEnemy`, `shiftPlayer`, `dropPlayer`, `raisePlayer`, `fill` (the scene's scale over the Renderer's, 1 = none), `uiScale`, `uiTopDy`, `card`, `grow`, `inward`, `topY`, `uiK`,
`failed`), `uiMap()` (below). The export `version` is 2.

`uiMap()`: where this frame's UI canvas went when WoobleView placed it (Fill Screen, a card), or
nil when the Renderer blitted it itself (its `blitCanvas` arguments say where). It is for a mod
drawing over the UI at window resolution (WoobleDex's Stat Hints, from `render.hud`): valid from
the UI canvas's blit until the next frame begins (`hd.uiLive`: set by the engine wrap's blit when
WoobleView placed the UI canvas, cleared by its `beginFrame` wrap). It is the live `hd.uiMap`: read it, never write or keep it. UI canvas pixel
(x, y) lands at window (`x + x * sx`, `Y + y * sy`), `Y` = `topY` when `banded` and y < `split` (an
upright battle's top band, moved up), else `y`; clip to `box` (or `topBox` / `lowBox` by band),
each `{x, y, w, h}`. While `winSerial == serial` the intro's black bars were drawn across the whole view,
open between the window rows `winTop` and `winBottom` (WoobOS puts them over its own boxes). The Renderer may blit the UI canvas again in the same frame (a docked text
box apart): the first is the one placed, the rest are taken as done. Tags are weak: an image that is freed drops its tag. Keep the tagged
image itself a real low-res picture: it is what shows whenever a frame falls back.

**A Pokemon drawn giant for a while** (Galar Rising's Dynamax, `max_raids` `src/dmax_ui.lua`):

- `barTop()`: `Bar.TOP` (124) when the bar was painted this frame or the last (`hd.barDrawn` /
  `hd.barRow`, set in gen3's `drawPanel`), else nil: where a mod's own battle overlay that
  clipped at the cart's text box (row 112) stops instead. `features.barTop`.
- `battleWeatherDrawn()`: true when `Scene.render` drew the battle's world this frame or the last
  (`Scene.drawnFrame` against `hd.frames`, counted in `endFrame`) with Battle Scene on: its
  weather and terrain are in it (`src/scene/battle_weather.lua`), so a mod with a 2D weather
  overlay of its own (Galar Rising's) leaves it off. `features.battleWeather`.
- `registerBattleWorld(key, spec)` / `battleWorldShown()`: a world of a mod's for the battles
  whose terrain key (`BattleBg.sheetKey`, the key `drawTerrain` gets) is `key` (Galar Rising's
  Ultra Space, `max_raids_ultra_<colour>`). `Scene.setWorld` checks and keeps it in
  `Scene.worlds` (`sky` a Texture, `ground` a colour or Texture, `haze` a colour, `light` an
  optional colour; colours clamped to 0..1); `Scene.forBattle` builds that key's battles with
  `buildWorld`: one flat floor mesh (layer `world`, left unsaturated)
  `WORLD_REACH` tiles every way about a stage at (0, 0), its art the colour in soft streaks
  (`floorArt`, repeating every `WORLD_TILE` tiles) or the mod's picture, the camera at
  its rest pose, the shadows as anywhere, no grid (so the Battle Camera's ray checks find
  nothing in the way). The mod's pictures are copied (`ownCopy`: drawn into a canvas of ours and
  read back, linear, the floor's wrapping) as `Scene.render` first draws the world, theirs left
  as they are. `hazeFor`, while the battle's own weather leaves the air clear, sets
  the light's haze to the world's (`WORLD_HAZE`, over `WORLD_FOG`) and its sun and shade to its
  tint. Render: `Render.skyPicture` draws the sky picture over the canvas (`SKY_COVER` times
  what covers it; sliding with the yaw as a sky at the horizon does, side by side copies mirrored;
  rising and falling with the pitch, clamped so no gap shows), and the shader's `uDissolve` fades
  the floor's alpha out between `WORLD_DISSOLVE`'s view depths (shares of the pose's distance:
  1.12 to 1.32, solid under the foe's feet at canvas row 70, all sky from row 44 up, the top of
  what Battle Fit shows at rest), so the sky shows through. `spec.props` (at most
  `WORLD_PROPS_MAX`): cards standing on the floor, `x` right and `z` away from the camera from the
  battle's middle (kept with the world's `z` negated: north), `h` tall (at most
  `WORLD_PROP_TALLEST`). `propMeshes` lays their soft shadows in one static mesh (layer
  `propShadows`: a disc, `softDisc`, `WORLD_PROP_SHADOW` of the card's width across and deep,
  just over the floor) and the cards in a dynamic mesh a picture (layer `props`), each card
  `h / cos(WORLD_PROP_LEAN)` long and its picture's width for that; `Render.faceCards` sets their
  corners in place (`setVertex`, no garbage) facing the pose's yaw, leant back
  `WORLD_PROP_LEAN` (the rest pitch: at rest as tall on screen as drawn), only when the yaw has
  changed. In `Render.draw` the props take `WORLD_PROP_FOG` (shares of the distance; at most that
  share of the haze), no dissolve, and `uMist`: where the floor has dissolved, their lowest
  `WORLD_PROP_MIST` tiles turn to the haze; the shadows draw with `uSoft` (no cut-out, the
  picture's alpha faded by the haze and the floor's dissolve) and leave no depth. The cards write
  depth, so `hd.occBegin` hides a battler behind one. At rest in 16:9 the window shows about 2.5
  tiles either side at the foe and about 3 tiles back: taller scenery belongs in the sky picture.
  `spec.wallpaper`: `Scene.wallpaperFor(key)` makes our copy on first ask (`ownCopy` copies with
  `replace` / `premultiplied`, straight alpha kept), and `fitTerrain`'s flat path hands it to
  `hd.backdrop` as `hires`: `drawBackdrop` works everything out in the wallpaper's pixels and
  scales its quads and draw to the larger picture (`record` clears `hires`). A registered world's
  wallpaper (`hires`, or any key in `Scene.worlds`: `hd.backdrop`'s `whole`) is drawn to its own
  foot, not cut at `fit.ground[2]` with the band above repeated as the cart's are (their rows past
  112 are black; a world's are floor): only a view past its foot repeats its last band. A battle already
  built keeps its world (`built[st]`). `battleWorldShown()` is the key `Scene.render` drew this
  frame or the last (`Scene.worldFrame` / `Scene.worldKey`, set only for a mod's world), else
  nil. `features.battleWorld`. Tests: `scene_test` (props refused and kept, the meshes, a card at
  rest and turned, the shadow disc, the wallpaper's copy), `hd_test` (the larger wallpaper drawn
  in the wallpaper's place).
- `battlerRect(key)`: a battler's body box as this frame drew it on the window (`x0, y0, x1, y1`,
  or nil when not drawn through WoobleView); key its side, or in a double battle its battler id.
  Recorded by `noteBattler` in the composite, off at each frame's start.
- `holdHud(who, on)`: while any holder holds it, the foe's HP box stays where it was (`heldDyTop`)
  and its place over the heads is not worked out again (fitStep's `fresh`); the camera still
  pulls back under it. Let go, the box stands there that frame too (no jump to where the anchor
  eased meanwhile) and eases on from the next.
- `reserveBottom(who, y)`: on an upright screen, `who` draws from window row `y` down during a
  battle (WoobOS's touch battle panel): `hd.reservedBottom` lowers `view.bottom` to it
  (src/engine.lua), so the picture docks there as on the touch controls. Without it a free upright
  picture is centred by the foe's HP box (`fit.raise`), so a big Pokemon, which raises the box,
  sinks the text box toward the screen's foot. Asked each frame; lapses after 10.
  `features.reserveBottom`.
- `claimBattleText(who, on)` (Gen 3): `who` draws the battle's text box and menus itself (WoobOS's
  Battle UI), so the Battle Text Box isn't wanted (`hd.textClaimed`, read by src/gen3.lua's
  `wanted`) and the battle is framed to the cart's row 112. Asked each frame; lapses after 10.
  `features.claimBattleText`.
- `boxDrop()` (Gen 3): how many canvas rows lower the player's HP boxes are drawn this frame
  (`Gen3.boxDrop`), for a mod that draws them itself. `features.boxDrop`.
- `giant(id, info)`: how the battle draws battler `id` giant now: `scale` over its own draw,
  `dx`, `dy` its centre's move (canvas px), `image` the picture in its place (a Gigantamax
  form's: tagged, its `lowPivot` at its feet), `grow` 0..1; nil when it is back to its size.
  Called each frame it is drawn so, before the battle's draw (a table the caller keeps): one not
  told of this frame or the last is off (`giantLive`, `hd.giantTick` each `endFrame`), so a mod
  that drops its record without a nil leaves nothing behind. `hd.giants[id]`, off at each
  battle's start (`giantsOff`). First told of already a quarter grown (a foe grown under Galar
  Rising's full-screen scene), the camera jumps out to it (`giantNew`) instead of easing, which
  left its head over the screen's top for a few frames. Then:
  - **The fit sees it as it rests at that size** (`hd.prefit`: the record's scale, centre and
    picture), so whatever a move does to it (a G-Max move's look hides it, swells it) the camera
    and the HP box never go back to its own size for a frame.
  - **Its feet stay on its own picture's**: `place` moves every draw of it (its rest record and
    the battle's draws) by the difference between where its own picture's pivot rests and where
    the giant's does (`g.fixX / fixY`, worked out once a frame), whatever offsets the mod gives.
  - **Classic battles:** its head kept under the foe's HP box where it stands under the box's
    columns (`fitSolveRaw`, backs marked `giant`), where other backs may reach behind the box.
  - **The 3D world, 3D Sizing on:** `giantSize` stands it from its own height (worldSize's, floors
    and all) toward `fit.giantHeight` (10.05 m: Celesteela's standing height in the sprite mods'
    measure, the tallest after Eternatus) by `grow`, through the player's soft ceiling for either
    side (`softCeiling(h, "player")`) and no room's ceiling (a foe's lower cap and a room's 3 m
    left a G-Max Lapras indoors hardly bigger than itself), Minimal's curve; at least
    `fit.giantMin` (1.5) times its own size, no taller than the camera shows at its furthest
    zoom from its feet, under the foe's HP box placed over the heads. Its shadow spans its body
    at that size.
- **A wash over the field** drawn with the UI (`fieldWash`: a fill across the whole width from
  the top to the text box's line, not the canvas's bottom; Galar Rising's red flash on a Max
  Move) is a `wash` item with Fill Screen, drawn over the view from its top to the text box's
  line on the screen. In the UI it crossed the split row (`uiStraddle`), and the foe's HP box,
  moved up with the top band, fell back to the cart's place for as long as it showed.
- **Driver:** `tests/drivers/dynamax_battle.lua` (Galar Rising and WoobleDex in mods/): a Gym
  Leader's battle, the lead Dynamaxed on turn 1 (`HD_GMAX=0` a plain Dynamax, `HD_PLAYER`,
  `HD_DOUBLE=1`, `HD_SCENE=on`, `HD_SIZEMODE`, `HD_SIZE`), the camera and the foe's HP box logged
  every frame with a shot whenever the box moves while a giant is out. `HD_FOEGIANT=1`: the foe
  full grown through `giant` alone. `HD_CHIPS=n` (`HD_CHIPS_MINE`, no Dynamax): each foe's stats
  changed for WoobleDex's stat chips, one shot.

## Tests

`luajit tests/hd_test.lua` (a fake `love.graphics`; no game needed). Every test file is listed by
exact path in `.modkitignore`. The drivers in `tests/drivers/` run in the game
(`POKEPORT_DRIVER`, each file's header says how) and screenshot what they check; for the Game
Boy games: `gen1_battle.lua` (with `GEN1_INTRO_SHOT`, `GEN1_COLORS` and `GEN1_FIT` on / off, `GEN1_MON` the lead), `gen2_battle.lua` (`GEN2_FIT` on / off, `GEN2_MON`, `GEN2_SLIDE_SHOTS` for the intro slide),
`field_gb.lua` (Field HD with Vivid Worlds: OG; `field_weather.lua` is Gen 3's, with Wilds of
Hoenn), `screens_gb.lua` (Red's whole screens) and
`dex_gb.lua` (the Pokédex and summary in each colour mode, HD on and off). Battle Scene:
`luajit tests/scene_test.lua` (camera, cells, stage search, spots, light, weather, registered
worlds, the Battle Camera, `src/upgrade.lua`) and the drivers `world_battle.lua` and
`papermon_battle.lua` (above) and `battle_camera.lua` (the Battle Camera: `CAM` yaw:pitch shots, a
held stick each way, a move each way at `CAM_MOVE_YAW`, the zoom, the option off; `CAM_DOUBLE=1` a
double battle, `CAM_DYNAMAX=1` a Gym Leader's battle with the player's Charizard Dynamaxed (Galar
Rising installed), `CAM_OCC_BIAS` the occlusion's bias (a large one turns it off),
`CAM_SPOT=MAP:find=0x015` stands the player in the thickest patch of a metatile (there, long
grass); logs each battler's projected foot, scale, body box and the pose's badness).

Keep [README.md](README.md) and the player guides in [docs/](docs) describing the mod as it is
now (players read them; the guides ship with the mod).
