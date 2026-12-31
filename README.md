<div align="center">

# WoobleView 🖥️

*Sharp Pokémon, battles that fit any screen, and battles set in a 3D world.*

<table>
<tr>
<td width="50%" valign="top" align="center">
<img src="docs/battle-3d.png" alt="A battle in SuperVoxel69's 3D Littleroot Town: Blaziken faces a wild Treecko, with the battle text box along the bottom"><br>
<sub>🏞️ A battle in SuperVoxel69's 3D Littleroot Town, Blaziken towering over a wild Treecko</sub>
</td>
<td width="50%" valign="top" align="center">
<img src="docs/ws-blur.png" alt="FireRed's title screen on a wide screen, the sides filled with a soft blur"><br>
<sub>🖥️ FireRed's title screen on a wide screen, the sides softly blurred</sub>
</td>
</tr>
</table>

</div>

The Pokémon games were drawn for a small, square-ish screen. Played on a phone or a wide monitor
they come out blocky and boxed in. WoobleView makes them look at home on the screen you're
playing on. Pokémon are drawn sharp instead of as blown-up pixels, and battles stretch to fill
your screen without black bars. And in the Gen 3 games, with a 3D overworld mod such as
SuperVoxel69 or Papermon, your battles can take place in that same 3D world. In HeartGold,
SoulSilver, Black and White they can take place in the game's own, and on a wide screen those
battles fill it from edge to edge.

It's a display mod for [Gen1Recomp](https://github.com/bryanthaboi/gen1recomp), made for FireRed,
LeafGreen, Ruby, Sapphire and Emerald. Red, Blue, Yellow, Gold, Silver and Crystal get the sharp
Pokémon too, and HeartGold, SoulSilver, Black and White the 3D battles and full-screen battles
([what works in which game](docs/games.md)). 🧪 Support for HeartGold, SoulSilver, Black and White
is in **beta**.

## ✨ What it does

### 🔍 Sharp Pokémon

With a sprite mod that supports it, Pokémon in battle, in the Pokédex and on the summary screen
are drawn at your screen's full resolution. Pokémon walking around the overworld glide smoothly
instead of stepping pixel by pixel. Menus and text always stay on top, and nothing ever goes
missing: any frame that can't be drawn this way is simply drawn the normal way.

### 🎥 Battles that fit your screen

Every Pokémon appears at the size your sprite mod gives it and is never cut off. If one won't
fit, it's shrunk just enough, or the camera pulls back for a moment. Move effects reach right to
the edges of your screen. Turn on **Fill Screen** and battles, menus, the Pokédex, the summary,
the bag and the intro fill any screen shape. On a phone held upright, the battle fills the space
above the text box and the touch controls.

HeartGold, SoulSilver, Black and White fill a wide window while you walk around, and with Fill
Screen their battles do too, moves and all.

In every Gen 3 game, the battle's text box and menus become one sharp, modern bar across the
bottom of the screen, in the game's own colours, and the same bar shows after a catch, when a
Pokémon evolves and when an egg hatches.

➡️ [More about fitting battles to your screen](docs/fitting-the-screen.md)

### 🏞️ Battles in a 3D world

Exploring in 3D with [SuperVoxel69](https://github.com/bryanthaboi/supervoxel69) or
[Papermon](https://github.com/Nexhas28/papermon)? Set **Battle Scene** to **3D** and battles
leave the flat backdrop behind. They open just as the game's own do, and you fight in the
very world you were just walking through. Every place has a few battle spots picked ahead, on its
most open ground and off the tall grass, so both Pokémon stand in plain view.

Pokémon stand at their real sizes, so a Wailord towers over a Pikachu. **3D Sizing** lets you
choose how true to life that is. The camera follows the battle, pulling back for giants and
coming in close for small Pokémon. 🎮 Want a closer look? In Papermon's world, your controller's
right stick, a right-mouse drag or a finger dragged across a touch screen moves the camera around
the battle, and the left stick, the mouse wheel or a pinch zooms.

HeartGold, SoulSilver, Black and White are already in 3D, so their battles need no other mod: set
**Battle Scene** to **3D** and they take place on the route, in the town or in the cave you're in,
moves and all. In HeartGold and SoulSilver the Pokémon stand at their real sizes there too. In Black
and White they keep the game's sizes, while its own battle camera sweeps through the place you're in.
A spot too cramped for a battle keeps the game's usual background.

Without a 3D overworld mod, Gen 3 battles keep the game's own backgrounds, sharp and fitted to your
screen as ever.

➡️ [Everything about 3D battles](docs/battle-scene.md)

## ⚙️ Options

Pick **WOOBLEVIEW** on the game's own OPTION screen, or open **OPTIONS → MODS → WoobleView**.
Everything is on by default except the 3D battles, which you can turn on whenever you like. Each game
shows only the options it can use.

| Option | Default | In short |
|---|---|---|
| **Battle HD** | On | Sharp Pokémon in battle. |
| **Battle Fit** | On | Pokémon at your sprite mod's sizes, never cut off. |
| **Fill Screen** | On | Battles and full screens fill your screen. |
| **Battle Textbox** | On | The modern battle text box (Gen 3 games). |
| **Battle Scene** | Classic | 3D: battles in SuperVoxel69's or Papermon's world while one is on, or in HeartGold's, SoulSilver's, Black's and White's own. |
| **3D Sizing** | Medium | How true to life the sizes are in 3D battles. |
| **Battle Camera** | On | Look around and zoom in 3D battles with a controller, mouse or touch screen. |
| **Camera Invert** | Off | Swap the camera's left-right, up-down, or both. |
| **Scene Blur** | On | A soft miniature-style blur in Galar Rising's Ultra Space battles. |
| **Field HD** | On | Sharp Pokémon in the overworld. |
| **Pokedex & Summary HD** | On | Sharp Pokémon in the Pokédex and summary. |

➡️ [Every option and choice explained](docs/options.md)

## 💾 Installation

You need Gen1Recomp 0.4.22 or later. Full-screen battles in HeartGold, SoulSilver, Black and White
need 0.4.25, and 3D battles in Black and White need 0.4.32.

1. Download the latest release from the
   [Releases](https://github.com/poooooby/gen3-hd-sprites/releases) page.
2. Import it with the Gen1Recomp Mod Manager, or drop it in your mods folder.
3. Enable it, and add a supported sprite mod (below) for sharp Pokémon.

## 🔗 Works With

- [WoobleSpritePack](https://github.com/poooooby/g9-battle-sprites-gen3): sharp battle and
  Pokédex sprites for every Pokémon.
- [Vivid Worlds](https://github.com/poooooby/wilds-of-hoenn) and
  [Vivid Worlds: OG](https://github.com/poooooby/vivid-worlds-og): overworld Pokémon drawn sharp
  and at their true sizes.
- [WoobleDex](https://github.com/poooooby/national_dex_gen3): its move animations play in full,
  filling your whole screen, in 3D battles too, and its stat chips stay on screen beside the HP
  boxes.
- [Galar Rising](https://github.com/poooooby/max-raids): a Dynamaxed Pokémon gets the room it
  needs, its feet where they stood, with the opponent's HP box held steady until it shrinks
  back. In 3D battles it grows as tall as the tallest Pokémon.
- [Facets](https://github.com/ElvieBlooms/facets): in Red, Blue and Yellow, WoobleView lets
  Facets take the lead in battles, so its battle scenes, boxes and borders show the way it draws
  them, around the game's own battle screen.
- [OmniUI](https://github.com/1Jamie/omni_ui): in FireRed, LeafGreen, Ruby, Sapphire and Emerald
  battles, OmniUI's HP boxes and menus sit over WoobleView's battle, 3D battles, Fill Screen and
  true-to-size Pokémon included, the battle filling the screen around them from its first frame
  to its last. On the other screens
  OmniUI redraws, Red to Crystal's battles included, WoobleView steps aside and lets it show them
  its way. Everywhere else, WoobleView works as usual.
- [SuperVoxel69](https://github.com/bryanthaboi/supervoxel69): while its 3D voxel overworld is
  on, Field HD pauses so the overworld is drawn its way, and comes back when you turn it off.
  Battles, 3D battles included, and the Pokédex stay sharp. With **Battle Scene** on **3D**,
  Gen 3 battles take place in its voxel world.
- [Papermon](https://github.com/Nexhas28/papermon): the same with its 3D overworld in FireRed,
  at any of its views, and in Crystal on the maps it draws in 3D. Its world stays on screen
  through the swirl into a battle. The FireRed and LeafGreen battles its **Battle Scenes** add-on
  sets in scenes of its own are its own: WoobleView steps aside for them. With the add-on off,
  and for the battles it leaves such as double battles, WoobleView's battle takes over, and with
  **Battle Scene** on **3D** it takes place in Papermon's own 3D world (with a Papermon version
  that shares its world for battles; otherwise on the game's backdrop).

## 📌 Good to Know

- 🧪 HeartGold, SoulSilver, Black and White support is in beta, so you may come across a battle in an odd
  spot or something that looks off. [Tell us](https://github.com/poooooby/gen3-hd-sprites/issues) the game
  and the place if you do.
- 🏞️ In the Gen 3 games, 3D battles need SuperVoxel69 or Papermon (FireRed and LeafGreen) with its 3D overworld on.
  HeartGold, SoulSilver, Black and White need neither: they use the game's own 3D world.
- 🖼️ Sharp, true-to-size Pokémon need a supported sprite mod. With the game's own sprites, Fill
  Screen still fits battles to your screen.
- 🛟 If something can't be drawn the new way, that moment is drawn the game's usual way and
  WoobleView tries again a couple of seconds later. If it keeps happening, it steps aside until
  you restart the game.

## 🪪 Credits

- **3D battles** build on [Emerald 3DS](https://github.com/ZallaxDev/emerald-3ds) by Zallax and
  contributors: the camera, the way a battle finds its place, and the light and
  weather in Galar Rising's Ultra Space are adapted from it. The battle text box's modern look
  follows its HD text box.
- The 3D worlds themselves are the work of
  [SuperVoxel69](https://github.com/bryanthaboi/supervoxel69) by bryanthaboi and
  [Papermon](https://github.com/Nexhas28/papermon) by Nexhas28.

## 💡 Inspirations

- [Pokémon FireRed 3DS](https://github.com/NachoGonzalez2001/Pokemon-FireRed-3DS) by
  NachoGonzalez2001 first showed Kanto standing in 3D.

---

Licence: [CC BY-NC-SA 4.0](LICENSE) (versions up to 0.6.0: MIT). Making a mod that uses it? See
[DEVELOPMENT.md](DEVELOPMENT.md).
