# 🏞️ 3D battles

[← Back to the README](../README.md)

With **Battle Scene** set to **3D**, your battles take place in the 3D world you're exploring
instead of on the game's usual backdrop. HeartGold, SoulSilver, Black and White bring that world
themselves. In the Gen 3 games it comes from a 3D overworld mod:

| 3D overworld | Games |
|---|---|
| [SuperVoxel69](https://github.com/bryanthaboi/supervoxel69) | FireRed, LeafGreen, Ruby, Sapphire and Emerald |
| [Papermon](https://github.com/Nexhas28/papermon) | FireRed and LeafGreen |

## Getting started in the Gen 3 games

1. Install SuperVoxel69 or Papermon and turn its 3D overworld on.
2. In WoobleView's options, set **Battle Scene** to **3D**.

That's all: your next battle is in 3D. Until that world has finished loading, and whenever no 3D
overworld is on, battles use the game's own backgrounds, with sharp Pokémon and Fill Screen as
usual. WoobleView brings no 3D world of its own.

## HeartGold and SoulSilver (beta)

These games' own world is already in 3D, so their battles need no other mod: set **Battle Scene** to
**3D** and that's it.

- Battles take place at an open spot near you: on the route, in town, in the cave or tower you're
  exploring, or out on the water while you surf. Trainer and double battles too.
- Moves play right in that world. Its colours dim, flash and shake with them, and a move with a
  backdrop of its own, like Psychic, still shows it.
- With the game's **High Res Models** on, the battle's world is drawn just as finely.
- In a dark cave such as Rock Tunnel, the battle shows the cave around you in a dim light, and at its
  full brightness once you've used Flash.
- In the Ecruteak Gym, every battle takes place by the entrance with darkness all around, so the
  hidden path stays a secret.
- The few places with no room for two Pokémon keep the game's own backgrounds.
- The Pokémon are the game's own, or your sprite mod's (such as WoobleSpritePack's) if it covers
  these games.
- They stand at their real sizes, with the same **3D Sizing** choices as the Gen 3 games: a Wailord
  towers over a Pikachu. The camera stays put here, so on Medium the biggest are scaled down to about
  2.3 m, and Accurate shrinks them only as far as the screen needs. Double battles keep the usual sizes.

## Black and White (beta)

These games' battles need no other mod either: set **Battle Scene** to **3D**, and instead of in an arena
they take place on the map you're exploring.

- Battles are set at an open spot near you: on the route, in town, in the cave or building you're in, or
  out on the water while you surf. Trainer, double, triple and rotation battles too.
- The game's own battle camera moves through that place as it does through its arenas: the sweep at the
  start, the close-ups of moves, the slow drift while you think.
- The season and the time of day are the ones outside.
- In a dark cave, the battle shows the cave around you in a dim light, and at its full brightness once
  you've used Flash.
- Pokémon keep the game's own sizes, and **Battle Fit** keeps the tall ones' heads in view.
- Places with no room for two Pokémon keep the game's arenas, and so do those with moving floors or curved
  paths, such as the gyms of Nimbasa, Driftveil, Mistralton, Icirrus and Opelucid. So do battles held
  elsewhere, such as link battles and the Battle Subway.
- It needs Gen1Recomp 0.4.32 or later; with an older one, battles keep the arenas.

The Battle Camera and the rest of this page are about the Gen 3 games.

## Where battles happen 🗺️

- **Battle spots:** Every place has a few battle spots, picked ahead as its most open ground:
  level floor or path with room around it, off the tall grass so both Pokémon stand in plain
  view, and nothing just in front of your opponent. A battle is set on the spot nearest you, so
  the battles in one area share the same view. Long routes, big towns and gyms with several rooms
  have a spot in each part, and a cramped room has its one best. Fishing and surfing battles have
  spots of their own on the water, and double battles have spots with room for all four Pokémon.
- **Good ground first:** Outdoors, a battle goes to open ground a little further along the same
  route rather than into grass or flowers close by.
- **Where there is no spot:** Underwater, or on a map another mod adds or changes, WoobleView
  looks for open ground around you: both Pokémon on ground they could stand on, nothing between
  them and nothing blocking the view.
- **No room:** A battle with no overworld around it, or no open ground nearby, keeps the game's
  own background.

## True to size 📏

Every Pokémon stands on the ground at its real size, with a map tile being about a metre, and
nearer the camera looks bigger. How true to life those sizes are is up to you, with **3D Sizing**:

| Choice | What you see |
|---|---|
| **Medium** (default) | Real sizes, with giants kept within reach and small Pokémon easy to see. Big Pokémon are gently scaled down the bigger they are, up to about 5 m tall (a little less for an opponent), so a Groudon still stands taller than a Blaziken and a Wailord towers over a Pikachu without leaving the screen. Very wide ones are kept to 6 m across, while a tall, thin Steelix keeps its height. The tiniest are raised so they're easy to see, and a long, low one like Zigzagoon a little more. |
| **Minimal** | Like Medium, with everyone drawn a little closer to the middle: small Pokémon a touch bigger, big ones a touch smaller. A Pikachu facing a Wailord is about 0.7 m against 3 m. |
| **Accurate** | Every Pokémon at its real measured height, so a Wailord dwarfs a Pikachu at over 6 m. They're scaled down only to fit the screen or the room. On a phone held upright, a giant can fill most of the view. |
| **Off** | Drawn and framed as in Classic battles, at your sprite pack's own sizes, shrunk only if too big. |

Indoors, the biggest are held to about a room's height, so a gym or a ship's cabin stays in
view. A small Pokémon beside a giant is drawn the same on an upright phone as on a wide screen.

**Double battles** 👥: the four Pokémon are drawn at your sprite pack's own sizes, as on the
game's own screen, which shows their differences best when four share it. The camera pulls back
only as far as it needs to keep every one of them in view.

## The camera 🎬

- **Entrance:** Battles open as the game's own do: the black bars part and both sides slide in,
  over the world around you.
- **Following the battle:** A single battle opens at the camera's usual view, so the trainer is
  shown at their proper size. As the opponent's Pokémon comes out, the camera zooms out to fit a
  giant, then adjusts again when yours comes out. It comes in close when every Pokémon on the
  field is small, and a little closer for a small opponent, always leaving the opponent some room
  from the top and side of the screen. One too big even for the widest view
  is shrunk just enough to fit.
- **Dynamax:** With [Galar Rising](https://github.com/poooooby/max-raids), a Dynamaxed Pokémon,
  yours or your opponent's, grows as tall as the tallest Pokémon stands outdoors (Eternatus
  aside), indoors too, and always at least half again its own size, on the same spot. The camera
  pulls back with it, and comes back in when it shrinks back.
- **Between Pokémon:** When a Pokémon faints, the camera holds still until the next one is out.
  It returns to its usual view for the trainer's last words.
- **Wide Pokémon:** A wide Pokémon steps back toward its own side of the screen, partly out of
  view, rather than reaching across the middle and covering its opponent. Most of it always
  stays in view. A Dynamaxed Pokémon instead steps back a little on the ground itself, away from
  its opponent, so two giants never crowd each other and stay planted wherever you turn the
  view; and while you've turned the view every Pokémon stays on its own spot.

## Look around 🎮

With **Battle Camera** on, you can move the camera around the battle once it has begun, and zoom
in and out. It works in Papermon's world and in Galar Rising's Ultra Space; SuperVoxel69's world is
built to be seen from the south, so there the camera stays put. Every Pokémon stands on its own spot on the ground, so as the view turns they
move with the world, growing as they come nearer and shrinking as they go further away, their
shadows under their feet.

- **Controller:** Push the right stick left or right to turn the view up to 45° either way
  around the middle of the battle, and up or down to tilt it, from near the ground to almost
  overhead. In Papermon's world it goes a little less far each way. Push the left stick up to zoom in and down to zoom out; the D-pad works the battle's
  menus meanwhile. Click the right stick to bring the view back.
- **Mouse:** Drag with the right mouse button to turn and tilt, and roll the wheel to zoom;
  double-click the right button to bring the view back. Over a 3D battle the wheel zooms the
  camera, not the game window.
- **Touch screen:** Drag one finger across the battle to turn and tilt, and pinch with two to
  zoom; double-tap to bring the view back. A tap still works the game as ever, and a touch on or
  close to the on-screen buttons, or on the strip they sit in, never moves the camera, so a thumb
  that misses a button doesn't swing the view.
- **Your way round:** If the camera turns the opposite way to what you expect, **Camera Invert**
  swaps the stick's and the drags' left and right, up and down, or both.
- **Always in view:** The camera pulls back as far as it needs to keep every Pokémon on screen,
  and zooms in only as far as keeps most of each one in view. It stops turning before one
  Pokémon would hide most of another.
- **Stays put:** The view stays where you leave it, through moves and turns. Each new battle
  starts at the usual view.
- **Moves:** Move effects fly from where the attacker stands to where its target stands. Effects
  that cover the whole screen stay flat.

It needs a sprite mod that draws the battle Pokémon in HD, such as WoobleSpritePack; without one,
the battle keeps its usual view. If you've bound the right stick, or the left stick's up and
down, to something in the game's CONTROLS, it does both.

## HP boxes 🏷️

The opponent's HP box (both of them in a double battle) sits just above the tallest Pokémon's
head, and the camera leaves room for it. It only moves when a new Pokémon comes out, so it never
jumps about when one faints or the battle ends.

## Moves 🎯

A move lands on the middle of the Pokémon it hits, however small or big, and its effects grow
with a giant: a Hyper Beam widens as it reaches a Wailord. Move effects fill your whole screen,
however far the camera pulls back.

## In SuperVoxel69's world 🧊

With SuperVoxel69's voxels on, battles take place in its voxel world, so a battle looks like the
overworld you just left. The Pokémon stand at their real sizes with a soft shadow under each.

- **The camera stays put.** SuperVoxel69's world is built to be seen from the south, so the
  **Battle Camera** doesn't turn the view.
- **In plain view.** The spots are picked so its buildings and walls leave both Pokémon in view,
  and all four in a double battle wherever a map has the room. What does stand in front of a
  Pokémon is drawn in front of it. In the few places where a wall would hide one completely, the
  battle uses the game's own background.
- **Its own light.** The world keeps SuperVoxel69's look. A battle's own weather and terrain
  aren't drawn in it.

## With Papermon 📜

- **In Papermon's world:** with Papermon's 3D view on in FireRed or LeafGreen, battles take place
  in its paper world, on clear ground off the grass, where it looks its best. The
  **Battle Camera** tilts from low over the ground to
  high above, turning only a little either way, since its world is built to be seen from the
  south. Nothing of its world stands in front of a Pokémon, and a battle's own weather and terrain
  aren't drawn in it. Dark caves are lit for the battle, Flash or not. This needs a Papermon
  version that shares its world for battles.
- **Papermon's Battle Scenes:** its add-on sets battles in 3D scenes of its own, with its own HP
  boxes. A battle it takes is all its own, from start to finish: WoobleView steps aside, with no
  3D battle, Fill Screen or Battle Text Box of its own, so the two never draw over each other. The
  battles it leaves, such as double battles and the Safari Zone, take place in Papermon's world
  as above, and so do all of them with the add-on's **Battle Scenes** option off.
- **Otherwise:** with Papermon's Original or HGSS view, or a Papermon that doesn't share its
  world, battles use the game's own backdrop, with Battle Fit and full-resolution Pokémon as
  usual.

## Galar Rising's Ultra Space 🌌

[Galar Rising](https://github.com/poooooby/max-raids) sets its Ultra Space battles in 3D worlds
of its own. With **Battle Scene** on **3D** they need no 3D overworld mod, and the battle's weather
and terrain fill them:

- **The battle's own weather:** When a move or an Ability changes the weather (Rain Dance,
  Drizzle, Sunny Day, Drought, Sandstorm, Hail, or a Max Move), the world changes with it: rain
  pours, a sandstorm sweeps the ground, a harsh sun bakes everything warm and bright, and hail
  falls as heavy ice under a cold grey sky. It eases in and out.
- **Terrain:** With [WoobleDex](https://github.com/poooooby/national_dex_gen3), Electric, Grassy,
  Misty and Psychic Terrain glow on the ground between the battlers in yellow, green, pink or
  violet, breathing slowly while they last, a deeper ring of the same colour round the edge. Each
  sheds something that drifts up and fades: leaves, sparks, puffs of mist or rings.
- **Scene Blur:** A soft, miniature-style blur on the far and near ground. Turn it off for a
  crisp view.
