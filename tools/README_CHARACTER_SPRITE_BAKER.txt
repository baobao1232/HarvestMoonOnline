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
transparent background. Directions are down, left, up and right. Rendered colors are quantized to the palette extracted from the existing idle_animation.png and Run_animation.png character sheets. The quantizer uses the nearest palette color per pixel and intentionally does not add dithering.

The baker reads the existing model at:
  Assest/Character/character.glb

Animation clips are mapped from the current runtime renderer:
  Idle, Run, Hoe, Water, Sickle, Chop

A missing animation clip is skipped with a warning. The baker uses the existing 2D character sprites as its color reference, so the GLB render is mapped into the same color palette instead of keeping its original 3D gradients. This aligns color treatment, but does not automatically reproduce hand-painted outlines or pixel-art anatomy. Review the generated sheets beside the game's existing pixel-art sprites before switching the runtime character over. After all 24 sheets are present, the in-game PixelCharacterRenderer automatically switches the player visual to the baked 2D sheets and disables the live 3D viewport. If any required sheet is missing, it safely falls back to the existing GLB viewport. Gameplay/network animation state continues to come from the existing AnimatedSprite2D controller.
