# Slide for GTA VI

Slide along the ground while you run, and aim, shoot or use Focus in the slide. A story mode mod, written as a Luau script for [VISE](https://github.com/letilav0/VISE). Version 0.31.0.

It uses only the game's own animations and sounds, and changes no game files.

## What you need

- Game build 1.0.2.1
- [VISE](https://github.com/letilav0/VISE) 0.9.0 or newer. 0.9.0 is the version it was tested with.
- A runner that VISE supports. It was tested with VODKA 0.8.1 only.

For single player only.

## Install

1. Close the game.
2. Press **Code > Download ZIP** at the top of this page and open the zip.
3. Copy the `scripts` folder from it into your runner folder, the one that holds the runner's `.exe` and VISE's own `scripts` folder. For VODKA that is the folder with `vodka.exe`. Let Windows merge the two `scripts` folders.

The files end up like this:

```text
<runner folder>/
  scripts/
    slide.luau
    slide/           readme, licence
```

Mod managers: use one that can put files into the runner folder. If yours puts everything into a `mods` folder, install by hand, because VISE doesn't look for scripts there.

To update, copy the new files over the old ones. Your settings are kept.

## Controls

| Action | Keyboard and mouse | Controller |
|---|---|---|
| Slide | Run, press **Ctrl** | Run, press B |
| Focus in a slide | Press **Ctrl** again | Press B again |
| Aim and shoot in a slide | As always | As always |

Open the VISE menu (F4 or Insert) for the settings. Changes apply at once.

## What it does

- You slow down on flat ground, slide for longer downhill, and stop at walls and edges.
- People you slide into are swept off their feet.
- A slide doesn't start while you attack, reload, throw, jump or climb.

## Settings

| Setting | Default | Range | What it does |
|---|---|---|---|
| On | on | on / off | Turns the whole mod on or off. |
| Key | CTRL | CTRL / LALT / C / X / Z / V / B | Press it while you run. Click to step through the keys. |
| Controller | B | B / LS / RS / off | The same for a controller. |
| Pose downhill | low | low / fast | Which of the game's two sliding poses is used. |
| Length (s) | 1.0 | 0.4 to 3 | How long a slide on flat ground takes. Downhill it goes on for longer. |
| Speed, 1 = as you ran | 1.15 | 0.8 to 2 | Speed at the start of the slide. |
| Getting up (s) | 0.9 | 0 to 2 | How long getting up takes. |
| Aim and shoot during it | on | on / off | You can aim and fire while you slide. |
| The gun points at the crosshair | on | on / off | Your right arm follows the crosshair. |
| Zoom out, 1 = off | 1.15 | 1 to 1.5 | How much wider the view gets in a slide. |
| Focus: press the key again | on | on / off | Press the slide key again in the slide for the game's own slow motion. |
| Focus ends with the slide | on | on / off | Off: it stays on until you end it or it runs out. |
| Sweep people off their feet | on | on / off | People you slide into fall over. |
| Sweep: how hard | 1 | 0.3 to 2 | How hard they are pushed. |
| Sweep: damage | 5 | 0 to 100 | Health points it takes. |
| Run at least (m/s) | 4.5 | 2.5 to 7 | You have to run this fast for a slide to start. |
| Animation speed | 1.4 | 0.7 to 2.5 | Speed of the sliding movement. |

## Uninstall

1. Close the game.
2. Delete `slide.luau` and the `slide` folder from `scripts`.
3. To remove the settings too, delete `slide.json` from `scripts/.data`.

## Known limits

- The gun may point away from the crosshair in a slide. Shots still go to the crosshair. Over the first slides with a gun the mod tries several ways to move the arm and keeps the best one.
- Another game build can break the mod, because it calls the game's functions directly.

## Something doesn't work?

1. Look in `vise.log` in the runner folder for lines that begin with `slide`. The mod writes one line when it loads.
2. For more detail, open `slide.luau`, change `LOG_DETAILS = false` to `true` and save. The game loads the file again by itself.
3. Open an issue with those lines, your runner and its version, and your VISE version.

## Credits

- [VISE](https://github.com/letilav0/VISE) by letilav0, which runs the script.

My other mod, [Weapon Throw](https://github.com/undefined20m/weapon-throw-mod-vi), works alongside this one. Neither needs the other.

## Licence

[MIT](LICENSE). This is a fan project and has nothing to do with Rockstar Games or Take-Two Interactive.
