HVM Character Sprite Baker
==========================

This is a standalone export tool. It does not replace the in-game character
or modify the current Player scene.

Usage
-----

1. Open the HVM project in Godot 4.6.
2. Open tools/CharacterSpriteBaker.tscn.
3. Run the scene (F6).
4. PNG sprite sheets are written to generated/character_pixel/.

Output
------

Each PNG is a horizontal sprite sheet. Frames are 64x64 pixels, with
transparent background. Directions are down, left, up and right.

The baker reads the existing model at:
  Assest/Character/character.glb

Animation clips are mapped from the current runtime renderer:
  Idle, Run, Hoe, Water, Sickle, Chop

A missing animation clip is skipped with a warning. Review the generated
sheets beside the game's existing pixel-art sprites before switching the
runtime character over. The existing GLB viewport renderer and gameplay
animation controller are left untouched by this tool.
