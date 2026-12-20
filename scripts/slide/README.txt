Slide 0.36.26 for GTA VI (game build 1.0.2.1)

Requires VISE 0.9.0 or newer. Single player only.

INSTALL
Close the game. Copy the scripts folder into your runner folder alongside
the runner executable. Keep the filename scripts/slide.luau when updating.
This preserves your settings and prevents two copies running at once.

CONTROLS
Run and press Ctrl or B on a controller to slide. Press it again for Focus.
Hold aim and look behind you to turn into the shot during a slide.

OPTIONAL DIVES
Dives are off by default. To enable them, open VISE with F4 or Insert,
select Slide and turn on Enable dives.
On open ground, double-tap Space within 0.32 seconds. Hold the direction
on the second tap. Movement is relative to the camera.

    W or no key    Forward
    A              Left
    D              Right
    S              Backward

You can hold aim before the first tap and shoot throughout the dive.
Dive fire timing uses normal shots from the same weapon this session.
Until enough shots are observed, the slide timing is used. Semiautomatic
weapons fire once per press. The game must report a ready weapon.
With dives enabled, a single Space tap waits up to 0.32 seconds for a second
tap before jumping. Turn off dives to restore immediate jumps.
The second tap starts the dive. Native Focus activates at push-off when
enabled and charged. With no Focus, the dive runs at normal speed.

SETTINGS
Open VISE with F4 or Insert and select Slide.
Slides are on by default and dives are off. Each has its own switch.
Your choices are saved.
Enable mod switches both off or restores your chosen combination.
If Space is bound to Slide, rebind Slide or turn slides off to use dives.
By default, you enter the slide at 92% of running speed. Without Focus on
flat ground, you get up after about 0.82 seconds or 4.6 metres, whichever
comes first. Adjust these controls in the Slide menu.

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
Forward dives start with a planted stride. The legs extend and the
shoulders roll into a belly landing. The character settles for 0.16
to 0.24 seconds before getting up.
The gun shoulder turns forward as the arm extends. Shots push the hand
back briefly. With a pistol, the left arm sweeps out for balance and
comes forward to cushion the landing. Side dives check the ground under
both legs, and backward dives take a little longer to settle. Aim and
fire remain available during the dive.
Dives begin in the selected direction and extend over drops. Recovery
starts after sustained ground contact. Forward drive cuts off after 0.95
seconds or 6.65 metres. If landing can't be confirmed and descent stops,
the mod releases control without forcing a get-up.
Ragdoll and swimming take priority. A frozen takeoff releases movement.
When available, VISE pose controls align the wrist during dives. Rifles
use both hands and directional aim poses. No separate dive DLL is needed.
Hold movement through landing to blend into a walk or run. You can steer
once the skid ends. A double tap during the final fade queues another dive.
Getting up (s) sets the recovery blend from 0.75 to 1.15 seconds for dives.
The camera follows you down and keeps the landing in frame.
When you sprint out of a slide with your gun lowered, the game handles
the arm swing while the get-up animation moves the legs.

THROWING DURING A SLIDE
With Weapon Throw 0.41.3, hold aim and press T or your configured throw
button during the slide. The mods coordinate the swing and release in Focus.

For the arm swing, leave these settings on (the defaults)
  Slide                 Aim and shoot during it
                        The gun points at the crosshair
  Weapon Throw          Throw animation

UNINSTALL
Close the game. Delete scripts/slide.luau and scripts/slide/.
Your settings remain in scripts/.data/slide.json.
