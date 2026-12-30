# 🏞️ 3D battles

[← Back to the README](../README.md)

With **Battle Scene** set to **Overworld**, your battles take place in the world around you, with
its 3D land, buildings and trees, instead of on the game's flat backdrop. This works in FireRed,
LeafGreen, Ruby, Sapphire and Emerald. Set it to **Modded** to battle in
[SuperVoxel69](https://github.com/bryanthaboi/supervoxel69)'s voxel world while it's on (see
[In SuperVoxel69's world](#in-supervoxel69s-world-)). With Papermon's 3D overworld on, battles take
place in Papermon's world, or in its Battle Scenes add-on's own scenes (see
[With Papermon](#with-papermon-)).

## Getting started

The first time you play each Gen 3 game, WoobleView asks whether you'd like 3D battles and
whether to build that game's 3D world now or a little at a time while you play. Building it all
at once takes a minute or two. You can also do it later with **Build 3D Cache**, or start over
with **Clear 3D Cache**. When an update improves the 3D world, WoobleView asks once whether to
rebuild it now or while you play. While Papermon's 3D overworld is on, or SuperVoxel69's voxels with
**Battle Scene** on **Modded**, it doesn't ask, and doesn't build a 3D world of its own (see
[With Papermon](#with-papermon-) and [In SuperVoxel69's world](#in-supervoxel69s-world-)).

Each battle's surroundings are put together during the screen wipe that opens it, so the battle
starts without a pause. With **Scene Cache** on, built towns and rooms are kept, so that goes
quicker still.

## Where battles happen 🗺️

- **Battle spots:** Every place has a few battle spots, picked ahead as its most open ground:
  level floor or path with room around it, off the tall grass so both Pokémon stand in plain
  view, and nothing just in front of your opponent. A battle is set on the spot nearest you, so
  the battles in one area share the same view. Long routes, big towns and gyms with several rooms
  have a spot in each part, and a cramped room has its one best. Fishing and surfing battles have
  spots of their own on the water. The world around the spot nearby is built ahead while you
  stand about, so the battle starts straight away.
- **Where no spot is near:** Where the map has changed since (a tree cut down, a door unlocked),
  in a double battle, underwater, or anywhere no spot is near, the battle is set on the nearest
  spot around you where both Pokémon stand on level, open ground, with nothing between them and
  nothing blocking the view. In a double battle that goes for all four Pokémon, each where it
  stands. Where it can, it also leaves room around them, so neither Pokémon stands pressed against
  a wall or a tree line. Where no spot is wholly clear, it picks the one that shows the most of
  them.
- **Towns and rooms:** Hoenn's and Kanto's towns, gyms, Pokémon Centers, Marts and many other
  buildings and rooms stand in 3D, rebuilt from the game's own art, along with the cable car up
  Mt. Chimney and the Acro Bike's rails. Places without a 3D model are drawn flat.
- **Trees and grass:** Trees stand in 3D with their leaves and trunks taken from your own
  game's art, so they always match it: the woods, Mossdeep's and Birth Island's great round
  trees, the ashen trees round Mt. Chimney and the shrubs secret bases hide in. Tall grass, ash
  grass too, rises in low tufts over the ground it grows on. Ruby and Sapphire's trees stand in
  their own drawing, a little different from Emerald's. A tree that a ROM hack draws
  differently stays flat.
- **Caves:** Hoenn's caves have their own 3D ground, from Granite Cave to Victory Road: ledges
  and slopes, bridges with the ground running on underneath, and loose rocks standing on the
  floor. Meteor Falls is still drawn flat.
- **Indoors:** Anything past the walls fades into the room's own colours instead of black.
  Battles inside the Abandoned Ship are fought out on its deck.
- **No world around you:** A battle with no overworld around it, or no open ground nearby, keeps
  the game's own background.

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

- **Entrance:** The camera swoops down from the overworld into the battle.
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

With **Battle Camera** on, you can circle the camera around the battle once it has begun, and
zoom in and out. Every Pokémon stands on its own spot on the ground, so as the view turns they
move with the world, growing as they come nearer and shrinking as they go further away, their
shadows under their feet.

- **Controller:** Push the right stick left or right to turn the view up to 45° either way
  around the middle of the battle, and up or down to tilt it, from near the ground to almost
  overhead. Push the left stick up to zoom in and down to zoom out; the D-pad works the battle's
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
  Pokémon would hide most of another, or before a tree, a wall or a building would hide most of
  one.
- **In the world:** A tree, a sign, a wall or a building that stands between the camera and a
  Pokémon is drawn in front of it, shadow and all, just as it would be in the world. Long grass
  never hides a Pokémon standing in it, however small.
- **Far off:** About twenty steps from the battle, the world fades into the haze and then the
  sky, so a low view across a route ends in a soft horizon. Leaving out what lies beyond keeps
  battles quick to start and smooth to play, most of all on phones and tablets.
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

## Light, weather and time ☀️🌙

- **Weather:** Sunlight, shadows, rain, sand, ash and fog fill the scene.
- **The battle's own weather:** When a move or an Ability changes the weather (Rain Dance,
  Drizzle, Sunny Day, Drought, Sandstorm, Hail, or Galar Rising's Max Moves), the world changes
  with it: rain pours, a sandstorm sweeps the ground, a harsh sun bakes everything warm and
  bright, and hail falls as heavy ice under a cold grey sky. It eases in and out, and when it ends
  the route's own weather comes back.
- **Terrain:** With [WoobleDex](https://github.com/poooooby/national_dex_gen3), Electric, Grassy,
  Misty and Psychic Terrain glow on the ground between the battlers in yellow, green, pink or
  violet, breathing slowly while they last. A deeper ring of the same colour marks the patch's
  edge, so it stands out on any ground, even Grassy Terrain on a grassy route. Each sheds
  something that drifts up and fades: Grassy Terrain little leaves, Electric Terrain sparks,
  Misty Terrain puffs of mist and Psychic Terrain rings.
- **Time of day:** With **Time of Day** on, outdoor battles are lit by the clock: a warm morning,
  the plain day, an orange evening and a blue, moonlit night, easing from one to the next, under
  a sky that deepens overhead with the hour and glows warm at sunset.
- **Which clock:** Ruby, Sapphire and Emerald follow the game's clock, FireRed and LeafGreen your
  device's. With [WoobleDex](https://github.com/poooooby/national_dex_gen3), battles follow its
  Clock Source and its Day & Night setting, so they match the overworld around you.
- **Scene Blur:** A soft, miniature-style blur on the far and near ground. Turn it off for a
  crisp view.

## In SuperVoxel69's world 🧊

With **Battle Scene** on **Modded** and SuperVoxel69's voxels on, battles take place in its voxel
world instead of WoobleView's, so a battle looks like the overworld you just left. Everything else
works as with **Overworld**: the same battle spots, the camera sweeping down from the overworld,
the Pokémon at their real sizes with a soft shadow under each, and the same HP boxes and text box.
WoobleView builds nothing of its own meanwhile, so there's nothing to wait for. A few things differ
there:

- **The camera stays put.** SuperVoxel69's world is built to be seen from the south, so the
  **Battle Camera** doesn't turn the view.
- **Spots in plain view.** In Ruby, Sapphire and Emerald the spots are picked so its buildings and
  walls leave both Pokémon in view, and all four in a double battle wherever a map has the room.
  What does stand in front of a Pokémon is drawn in front of it. In the few places where a wall
  would hide one completely, the battle uses the game's own background.
- **Its own light.** The world keeps SuperVoxel69's look, without WoobleView's time of day,
  haze, blur or a battle's own weather and terrain.

Until its world has finished loading, battles use the game's own backgrounds. Whenever its voxels
are off, **Modded** battles use WoobleView's own 3D world. With **Battle Scene** on **Overworld**,
they always do.

## With Papermon 📜

While [Papermon](https://github.com/Nexhas28/papermon)'s 3D overworld is on in FireRed or
LeafGreen, WoobleView never sets a battle in its own world, so the battle always matches the
overworld you just left. It doesn't build its own 3D world meanwhile either, so there's nothing to
wait for and nothing extra kept on your device, and the first-run question about 3D battles stays
away. Turn Papermon's 3D view off, and WoobleView's world builds and asks as usual.

- **Papermon's Battle Scenes:** its add-on sets battles in 3D scenes of its own, with its own HP
  boxes. A battle it takes is all its own, from start to finish: WoobleView steps aside, with no
  3D battle, Fill Screen or Battle Text Box of its own, so the two never draw over each other.
- **In Papermon's world:** with the add-on's **Battle Scenes** option off, and for the battles it
  leaves such as double battles and the Safari Zone, **Battle Scene** on **Overworld** or
  **Modded** sets the battle in Papermon's own 3D world, at the same battle spots, on clear
  ground off the grass, where its paper world looks its best. In FireRed (and in LeafGreen
  wherever its maps are the same) the spot is also worked out ahead for every other place a
  battle can start, story spots like gyms and Silph Co. included, so the battle begins straight
  away; where the map has changed since (a tree cut down, a door unlocked), the spot is found as
  the battle starts, which takes a moment. The camera sweeps down from Papermon's overworld view, and from there it works as in WoobleView's
  world: the Pokémon at their real sizes with a soft shadow under each, WoobleView's HP boxes and
  text box, and the **Battle Camera**. There it tilts from low over the ground to high above, and
  turns only a little either way, since Papermon's world is built to be seen from the south.
  Nothing of its world stands in front of a Pokémon, and a battle's own weather and terrain
  aren't drawn in it. This needs a Papermon version that shares its world for battles.
- **Otherwise:** with Papermon's Original or HGSS view, or a Papermon that doesn't share its
  world, battles use the game's own backdrop, with Battle Fit and full-resolution Pokémon as
  usual.
