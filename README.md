# Slide and Shootdodge for GTA VI

Slide while running, aim and shoot, or throw a weapon with [Weapon Throw](https://github.com/undefined20m/weapon-throw-mod-vi). Dive in any direction with the optional shootdodge. Slides are on by default. Dives are off. This story mode mod uses [VISE](https://github.com/letilav0/VISE). Version 0.36.70.

It uses only the game's own animations and sounds, and changes no game files.

## What you need

- Game build 1.0.2.1
- [VISE](https://github.com/letilav0/VISE) 0.9.0 or newer. 0.9.7 is recommended, and needed for some controllers. It was tested with 0.9.0 and 0.9.7.
- A runner that VISE supports. It was tested with VODKA 0.8.1 only.

For single player only.

## Install

1. Close the game.
2. Download the ZIP from [Releases](https://github.com/undefined20m/slide-mod-vi/releases) and open it.
3. Copy the `scripts` folder from it into your runner folder, the one that holds the runner's `.exe` and VISE's own `scripts` folder. For VODKA that is the folder with `vodka.exe`. Let Windows merge the two `scripts` folders.

The files end up like this:

```text
<runner folder>/
  scripts/
    slide.luau
    slide/           readme, licence
```

Mod managers: use one that can put files into the runner folder. If yours puts everything into a `mods` folder, install by hand, because VISE doesn't look for scripts there.

To update, merge the folders and replace `scripts/slide.luau`. Leave `scripts/.data/slide.json` in place. Your saved settings carry over, including the dive switch, key and controller bindings. The ZIP contains no settings file.

## Controls

| Action | Keyboard and mouse | Controller |
|---|---|---|
| Slide | Run, press **Ctrl** | Run, press B / Circle |
| Focus in a slide | Press **Ctrl** again | Press B / Circle again |
| Aim and shoot in a slide | As always | As always |

Open **F4 or Insert → Extensions & Custom Menus → Slide**. Choose a controller button from the list. The current binding is marked **[selected]**. **Disable controller button** leaves keyboard controls active. This menu also lets you switch the mod, slides and dives on or off.

The floating **Slide** window has the advanced settings when the Luau overlay is available. To change the key, click **Slide key** in the menu and press the new one. Esc leaves it as it was. The keys for walking, the mouse buttons for aiming and shooting, and the keys that open the menu can't be chosen.

### Optional dives

Dives are experimental and off by default. To try them, press **F4** or **Insert**, open **Extensions & Custom Menus → Slide** and turn on **Enable dives**. The two moves have independent switches.

Double-tap **Space** on open ground to dive. Hold **W** for forward, **A** for left, **S** for backward or **D** for right on the second tap. Combine keys for diagonals or point the left stick in any direction while double-tapping **Space** on the keyboard. Travel follows the camera at takeoff. Turning the camera during flight changes your aim and body roll while you keep moving in the original direction. With no direction held you dive forward. Hold aim before the first tap to start the dive already aiming.

With dives enabled, a single Space press can wait up to 0.32 seconds for another tap. Turn dives off to restore immediate jumps. If you use Space for slides, rebind it or switch slides off before using dives.

## What it does

- With Weapon Throw 0.41.3 or newer, hold aim and press your throw button during a slide. The arm draws back beside your head, releases the gun at the fastest part of the swing and follows through across your body, even in Focus.
- Dives use native Focus automatically when charged. With an empty meter you dive at normal speed.
- Keep holding the direction of a forward or side dive as you land, without aiming, to get up straight into a run. When diving off a ledge, recovery waits for ground contact.
- Look behind you while aiming in a slide to turn into the shot.
- You slow down on flat ground, slide for longer downhill, and stop at walls and edges.
- People you slide into are swept off their feet.
- Focus in a slide uses up the Focus meter, as it does anywhere else, and ends when the meter is empty.
- A slide doesn't start while you attack, reload, throw, jump or climb.

## Settings

| Setting | Default | Range | What it does |
|---|---|---|---|
| Enable mod | on | on / off | Turns the whole mod on or off without changing either switch below. |
| Enable slides | on | on / off | Allows running slides. |
| Enable dives | off | on / off | Allows directional dives with a double tap of Space. |
| Slide key | Ctrl | any key | Press it while you run, and again in the slide for Focus. |
| Slide button, controller | B | off or a button | The same for a controller. |
| Pose downhill | low | low / fast | Which of the game's two sliding poses is used. |
| Slide acceleration (%) | -8 | -20 to 100 | Start at running speed at 0. Negative values slow entry. Positive values add speed over the first quarter second. |
| Slide distance limit (m) | 4.6 | 0 to 20 | Start getting up at this distance or sooner if you slow down. 0 disables the limit. Movement during recovery is excluded. |
| Slide duration (s) | 0.82 | 0.4 to 3 | Time before getting up on flat ground. Downhill slides can last longer. |
| Extra slide in Focus (%) | 20 | 0 to 50 | Extends remaining slide time and distance only during Focus. Set to 0 to disable. |
| Getting up (s) | 0.9 | 0 to 2 | How long getting up takes. Dives use 90% of this value, limited to 0.54–1.05 seconds. |
| Aim and shoot during it | on | on / off | You can aim and fire while you slide. |
| The gun points at the crosshair | on | on / off | Your right arm follows the crosshair. Without aiming you hold the gun forward. |
| The view follows you down | on | on / off | The camera moves down and back in a slide, so that you stay in the picture. |
| Zoom out, 1 = off | 1.15 | 1 to 1.5 | How much wider the view gets in a slide. |
| Use Focus | on | on / off | Press the slide key again for Focus. Dives use it automatically when charged. |
| Focus uses up the meter | on | on / off | Off: Focus in a slide is free. |
| End Focus when getting up | on | on / off | Ends automatic Focus just after recovery starts on a forward dive and as you start getting up on other dives and slides. Preserves manually activated Focus. |
| Sweep people off their feet | on | on / off | People you slide into fall over. |
| Sweep: how hard | 1 | 0.3 to 2 | How hard they are pushed. |
| Sweep: damage | 5 | 0 to 100 | Health points it takes. |
| Run at least (m/s) | 4.5 | 2.5 to 7 | You have to run this fast for a slide to start. |
| Animation speed | 1.4 | 0.7 to 2.5 | Speed of the sliding movement. |

## Uninstall

1. Close the game.
2. Delete `slide.luau` and the `slide` folder from `scripts`.
3. To remove the settings too, delete `slide.json` from `scripts/.data`.

## Throwing during a slide

For the slide throw animation, leave **Aim and shoot during it** and **The gun points at the crosshair** on in Slide. Leave **Throw animation** on in Weapon Throw. All three are on by default.

## Known limits

- Dives are still experimental. The latest dive changes were tested mostly on NPCs, so reports from normal play are welcome.
- The gun can point away from the crosshair during a fast camera turn in a dive. Collisions can interrupt the landing.
- After a rifle or empty-handed backward dive is cut short just after takeoff, the character can take a moment to straighten up.
- Some PlayStation controllers are not detected on older VISE versions. Update VISE to 0.9.7. If the button still does nothing, look for “controller seen” in `vise.log` with detailed Slide logging enabled.
- When VISE sees no controller, the mod reads the game’s own controls instead. The buttons then follow the game’s Standard layout: B / Circle is whatever the game uses to crouch. LB and the D-pad can’t be used as the slide button this way.
- Some picked-up guns, including the Klose K17, can leave the hand without a visible arm swing during a slide. With detailed Slide logging enabled, look for “throw arm not guided” in `vise.log`.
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
