Slide and Shootdodge 0.36.70 for GTA VI (game build 1.0.2.1)

Requires VISE 0.9.0 or newer. Single player only.
VISE 0.9.7 is recommended. If a PlayStation controller does nothing,
update VISE first.

INSTALL
Close the game. Copy the scripts folder into your runner folder alongside
the runner executable. Keep the filename scripts/slide.luau when updating.
Merge the scripts folder and leave scripts/.data/slide.json in place.
All saved settings carry over, including your dive and controller choices.
Only new installations and settings without a saved value use the defaults.

CONTROLS
Run and press Ctrl or B on a controller to slide. Press it again for Focus.
Hold aim and look behind you to turn into the shot during a slide.

OPTIONAL DIVES
Dives are experimental and off by default. To enable them, open VISE with F4 or Insert,
select Extensions & Custom Menus, then Slide and turn on Enable dives.
On open ground, double-tap Space within 0.32 seconds. Hold the direction
on the second tap. Movement is relative to the camera.

    W or neutral   Forward
    A              Left
    D              Right
    S              Backward
    W+A or W+D     Forward left or right
    S+A or S+D     Backward left or right

For any angle, point the left stick and double-tap Space on the keyboard.
WASD takes priority. Turning the camera after takeoff changes where you
aim while you keep travelling in the direction you chose.

You can hold aim before the first tap and shoot throughout the dive.
With a pistol the gun arm extends as you push off, follows the aim
through the roll and bends to absorb recoil and the landing.
During a turn the free hand trails to the side. The landing animation
takes over both arms as you roll onto a shoulder.
Dive fire timing uses normal shots from the same weapon this session.
Until enough shots are observed, the slide timing is used. Semiautomatic
weapons fire once per press. The game must report a ready weapon.
With dives enabled, a single Space tap waits up to 0.32 seconds for a second
tap before jumping. Turn off dives to restore immediate jumps.
The second tap starts the dive. Native Focus activates at push-off when
enabled and charged. With no Focus, the dive runs at normal speed.

SETTINGS
Open VISE Menu with F4 or Insert. Go to Extensions & Custom Menus,
then Slide. Choose the row with your preferred controller button.
The current button is marked [selected]. B / Circle is the default.
Disable controller button leaves the keyboard binding active.
This page also has switches for the mod, slides and dives.
The separate floating Slide window contains the advanced settings
when the Luau overlay is available.
Slides are on by default and dives are off. Each has its own switch.
Your choices are saved.
Enable mod switches both off or restores your chosen combination.
If Space is bound to Slide, rebind Slide or turn slides off to use dives.
By default, you enter the slide at 92% of running speed. Without Focus on
flat ground, you get up after about 0.82 seconds or 4.6 metres, whichever
comes first. Adjust these controls in the floating Slide window.

Slide acceleration (%)    0 keeps running speed. Negative values slow
                          entry. Positive values add speed over 0.25 s.
Slide distance limit (m)  Start getting up at this distance or sooner
                          if you slow down. Set to 0 for no limit.
Slide duration (s)        Time on flat ground before getting up.

Extra slide in Focus (%)  Default 20, range 0 to 50. While Focus is
                          active, this extends the remaining slide time
                          and distance. Set to 0 for the normal slide.

The distance limit excludes movement during the get-up. These four
settings apply only to slides. Your saved settings take precedence.
With End Focus when getting up enabled, forward dives keep automatic Focus
through touchdown and the first 0.08 seconds of recovery. For slides and
other dives it ends as recovery begins. Manual Focus stays on.
Forward, side and diagonal dives keep one pose until landing. Look
along your path to fly belly-down. Turn the camera left to roll clockwise
as seen from your feet, or right to roll the other way. Looking back rolls
you onto your back with your hands reaching toward your feet. You land on
your forearms or brace with one hand and roll onto a shoulder.
You can turn the camera without holding aim.
The body rolls once the torso extends. You can keep turning the camera
past 180 degrees in either direction. A sustained rearward sweep carries
the roll through to the opposite shoulder.
When looking to the side or behind,
you turn toward the view as you get up. If the game
interrupts the flight, Slide tries to resume the current pose once without
repeating takeoff. Starting a backward dive with S uses its own animation.
On a drop you stay extended until landing. Recovery starts after sustained
ground contact. The mod stops pushing after 0.95 seconds or 6.15 metres
forward (6.65 metres for other directions), whichever comes first.
If landing cannot be confirmed and descent stops, the mod releases control
without forcing a get-up.
Ragdoll and swimming take priority. A frozen takeoff releases movement.
When available, VISE pose controls align the wrist during dives. Rifles
are aimed with one arm in a dive. No separate dive DLL is needed.
After a forward or side dive, keep holding the direction you dived in,
without aiming, to get up straight into a run. Otherwise you push up in
place. Release movement to stand still. Backward dives get up in place.
A double tap during the final fade queues another dive.
Dive recovery takes 90% of Getting up (s), from 0.54 to 1.05 seconds.
At the default setting it takes 0.81 seconds. The backward dive fades
out as the get-up starts. Takeoff blends from your current stance.
Backward dives release the gun arm on recovery unless you are aiming,
and skip the get-up if you have already landed on your feet.
The camera follows you down and keeps the landing in frame.
The running get-up animates both arms until your stride takes over.
Running back releases the slide's forward push so you can turn around.

THROWING DURING A SLIDE
With Weapon Throw 0.41.3 or newer, hold aim and press T or your configured
throw button during the slide. Both mods coordinate the swing and release,
even in Focus.

For the arm swing, leave these settings on (the defaults)
  Slide                 Aim and shoot during it
                        The gun points at the crosshair
  Weapon Throw          Throw animation

UNINSTALL
Close the game. Delete scripts/slide.luau and scripts/slide/.
Your settings remain in scripts/.data/slide.json.
