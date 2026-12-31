# 🎥 Fitting battles to your screen

[← Back to the README](../README.md)

WoobleView draws battles for the screen you actually have, whether it's a wide monitor, a tablet
or a phone held upright, instead of a small box in the middle of it.

## Your sprites, as drawn

With **Battle Fit** on, every Pokémon is drawn at the size your sprite mod gives it, in single
and double battles. If one is too big for its space, it's shrunk just enough to fit, so it's
never cut off by the top or the sides of the screen.

Sometimes a Pokémon still won't fit, say when a head is flung high in its animation. Then the
camera pulls back just enough to show it in full, and eases back in once it's done.

In Black and White, big Pokémon such as Serperior lose their heads off the top of the screen while
you pick a move. With Battle Fit on they're drawn just small enough to show whole; every other
Pokémon keeps the game's size.

## Moves in full

When the camera pulls back, a move's effects, backgrounds and waves reach the edges of your
screen, instead of stopping in a box the size of the original screen. With
[WoobleDex](https://github.com/poooooby/national_dex_gen3), its move animations play in full too,
their backgrounds, waves and mists filling your whole screen.

## Filling the screen

With **Fill Screen** on, battles, menus, the Pokédex, the summary, the bag and the intro fill any
screen shape without black bars, while the text box and HP bars stay sharp.

In Gen 3's classic battles and double battles, the opponents' HP boxes move up to the top of the
screen, which gives the Pokémon more room. In a double battle they leave room above for
WoobleDex's stat chips beside them. Gold, Silver and Crystal keep the game's own framed
screen.

In Red, Blue and Yellow, a filled battle is the whole screen, so the game's **BATTLE BG** option
has nothing around the battle to colour: with it on WORLD, battles still fill the screen with
their own field, and the map shows round the battle again when Fill Screen is off.

With [Facets](https://github.com/ElvieBlooms/facets) in Red, Blue and Yellow, Facets takes the
lead in battles: they keep the game's own screen, with Facets' battle scenes, boxes and borders
round it, and WoobleView doesn't fit or fill them. Everywhere else WoobleView works as usual.

With [OmniUI](https://github.com/1Jamie/omni_ui)'s modern UI on, its HP boxes and menus go over
the Gen 3 games' battles, and WoobleView still draws the battle underneath: Battle Fit, Fill
Screen, true sizes and 3D battles all work. OmniUI's boxes and menu stay where it lays them out,
in the game's frame, and the battle fills the screen around them, the same from the intro to the
last turn, so big Pokémon keep the room Fill Screen gives them. The Battle Text Box sits those
battles out (OmniUI's own menu takes the text box's place), and a big Pokémon of yours can reach
down behind that menu, as it does behind the game's own text box. Red to Crystal's battles, and
the menus and other screens OmniUI redraws, are left to it: there WoobleView doesn't fit, fill or
move anything. Turn OmniUI's MODERN HIGH-RES UI off and WoobleView takes them all back.

When KantoGear's GEAR screens take the battle's menus to their own screen, nothing is left at
the bottom of the battle, so your Pokémon's HP box moves down into that space to sit level
with your Pokémon's feet, upright or sideways, and always stays on the screen.

### HeartGold, SoulSilver, Black and White (beta)

These games fill a wide window by themselves while you walk around, but show their battles in a
small 4:3 picture. With **Fill Screen** on, the battle goes on to the edges:

- In HeartGold and SoulSilver, the 3D world or the game's own backdrop reaches across the screen, and
  so do the backgrounds, flashes and waves of moves. In Black and White it's the battle's 3D arena, or
  the map with Battle Scene on 3D.
- The Pokémon, HP boxes, text and menus keep their usual size and place in the middle. Where a menu
  takes the battle's place, such as the Bag, the battle shows darkened around it.
- On a phone held upright, the battle fills the space above and below.
- With the game's two screens shown one above the other, both keep their usual shape.

It needs Gen1Recomp 0.4.25 or later.

## On a phone 📱

Held upright, the text box runs full width above the touch controls and the battle grows into
the space above it. In classic battles the opponent's HP box stays put just inside the battle's
top edge, whatever the Pokémon are doing. Whatever shows below the text box fades gently into
shadow toward the bottom of the screen, so the battle itself stands out and the extra ground
is easy on the eyes.

## A modern battle text box 💬

In Ruby, Sapphire, Emerald, FireRed and LeafGreen, **Battle Textbox** redraws the battle's text
box and its FIGHT / BAG and move menus as one smooth bar across the bottom of the screen, in the
game's own colours, joined side by side: in Hoenn the red-framed teal message box and white
menus, in Kanto the gold-framed blue message box and white menus with their violet frames.

- The bar spans the whole width of any screen, with your text on the left and the menu on the
  right.
- It's a quarter shorter than the game's own box, so more of the battle shows above it.
- The same bar carries the words after a catch (the Pokédex page and the nickname question),
  when a Pokémon evolves and when an egg hatches.
- When KantoGear's GEAR screens take over the battle's menus, the
  bar and the battle's text step aside.
