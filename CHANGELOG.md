# Changelog

## 0.36.70

### Shootdodge: new get-ups

This version changes how you get up from a dive, and how your gun arm moves while you do.

**Dives are still experimental, so they are off by default.** To turn them on, open **F4 or Insert → Extensions & Custom Menus → Slide** and switch on **Enable dives**. Then double-tap **Space** while holding a direction. If you update and had already turned dives on, they stay on.

- **Land running.** After a forward or side dive, keep holding the direction you dived in and don't aim. You push up from your hands, bring a knee under you and go straight into a run. Let go of the key just after landing and you stand up instead.
- **Smoother push-up.** If you aim, let go or hold another direction, you still get up with the push-up. It no longer snaps upright just after a forward or side landing.
- **Backward dives** now rise from further back, with a slower version of the slide's get-up.
- **No more folded gun arm.** With a pistol, the arm used to fold up beside the shoulder as you got up from a backward dive. It now moves with your body. If you are aiming, it points where you aim.
- **Better aim with VISE 0.9.7.** The wrist now turns to line the gun up with your aim during a dive. This correction had no visible effect before.
- Getting up from a dive takes a little longer: 0.81 seconds at the default setting instead of 0.63. **Getting up (s)** still adjusts it.

Slides work the same as in 0.36.67. All saved settings and controller bindings carry over.

### Controllers

**PlayStation controllers:** if yours does nothing in the mod, update VISE to 0.9.7. VISE 0.9.0 can miss controllers that VODKA passes to the game itself, such as the DualSense. In our test, VISE 0.9.7 detected a controller that 0.9.0 missed. We have not tested with a real DualSense, so please report whether yours works.

### Known issues

- Dives are still experimental. The latest dive changes were tested mostly on NPCs, so reports from normal play are welcome.
- The gun can point away from the crosshair during a fast camera turn in a dive. Collisions can interrupt the landing.
- After a rifle or empty-handed backward dive is cut short just after takeoff, the character can take a moment to straighten up.
- Some PlayStation controllers are not detected on older VISE versions. Update VISE to 0.9.7. If the button still does nothing, look for “controller seen” in `vise.log` with detailed Slide logging enabled.
- Some picked-up guns, including the Klose K17, can leave the hand without a visible arm swing during a slide. With detailed Slide logging enabled, look for “throw arm not guided” in `vise.log`.

## 0.36.67

The mod is now called **Slide and Shootdodge**. The script is still `slide.luau`, so updating replaces the old version and keeps your settings.

### Shootdodge: new directional dives

Dive in any direction, keep shooting and roll in mid-air to follow your view. Dives have been reworked since 0.36.26 and are the main addition in this version.

**Dives are still experimental, so they are off by default.** To turn them on, open **F4 or Insert → Extensions & Custom Menus → Slide** and switch on **Enable dives**. Then double-tap **Space**. If you update and had already turned dives on, they stay on.

- **Any direction.** Hold WASD on the second tap, including diagonals. You can also point the left stick at any angle while you double-tap Space on the keyboard. You can dive from a standstill.
- **Turn the camera in mid-air.** You keep travelling in the direction you chose while the body rolls to follow your view, even past 180 degrees.
- **Aim through the roll.** The gun arm follows the crosshair while the free arm trails for balance. Rifles are now aimed one-handed in a dive.
- **Smoother flight.** Forward and side dives keep one pose from takeoff to landing, so the body no longer tilts or shakes halfway through. Dives build speed during the first step and stay lower, so they look less floaty.
- **Backward dives** have their own smoother fall, land face up and use a shorter get-up. With a pistol, you keep your grip as you get up.
- **Landings** wait for real ground contact and carry momentum into a short skid on clear, level ground. At the default setting, getting up takes 0.63 seconds. If you are already standing when you land, the get-up is skipped.
- The arms no longer whip back when a side dive lands, and wrists bend less.
- If a fall or a quick turn interrupts a dive, it resumes the pose instead of standing up in mid-air.
- Fixed empty-handed backward dives that could leave the character lying on the ground.
- Short dives onto level ground briefly prevent ragdoll at touchdown.

As before, dives start native Focus automatically when the meter is charged and run at normal speed when it is empty.

### Slides, controls and settings

- Change the controller button, or switch the mod, slides and dives on or off, under **F4 or Insert → Extensions & Custom Menus → Slide**. The menu shows Xbox and PlayStation labels. You can also disable the controller button and keep your keyboard key.
- Fixed a T-pose when running out of a slide.
- Turning back as you get up releases the forward push, so you can change direction sooner.
- Updating keeps all saved settings, including the dive switch, custom bindings and acceleration. Older saves with a 30% boost now keep it even if they have no distance setting.

### Known issues

- Dives are still experimental. The latest dive changes were tested mostly on NPCs, so reports from normal play are welcome.
- The gun can point away from the crosshair during a fast camera turn in a dive. Collisions can interrupt the landing.
- After a rifle or empty-handed backward dive is cut short just after takeoff, the character can take a moment to straighten up.
- One player reported that Circle on a DualSense did not start a slide even though Ctrl worked. The cause is unknown. Check `vise.log` for the controller name and whether VISE registered the press.
- Some picked-up guns, including the Klose K17, can leave the hand without a visible arm swing during a slide. With detailed Slide logging enabled, look for “throw arm not guided” in `vise.log`.

## 0.36.26

- **Slides are on and dives are off by default.** Space keeps its normal jump behavior. To try directional dives, press **F4** or **Insert**, open **Slide** and turn on **Enable dives**.
- Slides start at 92% of running speed. By default, you start getting up after about 0.82 seconds on flat ground or 4.6 metres, whichever comes first.
- When you sprint out of a slide with your gun lowered, the game controls the arm swing. Sprint momentum carries through the last frame of the get-up.
- **Extra slide in Focus (%)** gives you 20% more time and distance while Focus is active. Your weapon fires at the same rate. Set this to 0 to keep the usual slide length.
- Adjust **Slide acceleration (%)**, **Slide distance limit (m)** and **Slide duration (s)** in VISE. A distance limit of 0 leaves distance uncapped. The limit controls when you start getting up.
- You can look behind you while aiming in a slide. Weapon grip and aim blend into the get-up animation.
- With dives enabled, double-tap **Space** to dive while aiming or shooting. Hold **W**, **A**, **S** or **D** on the second tap to dive forward, left, backward or right relative to the camera. With no direction held, you dive forward.
- Dives use native Focus automatically when charged and play at normal speed with an empty meter. By default, automatic Focus ends 0.08 seconds into a forward dive’s get-up animation. For other dives and slides it ends as you start to get up. Focus you started yourself stays on.
- Forward dives start with a planted stride. The legs extend and the shoulders roll into a belly landing. The camera eases back during takeoff. The gun shoulder turns into the reach and the arm recoils with each shot. With a pistol, the left arm follows the body through the dive and swings forward to cushion the landing. Side dives check the ground under both legs to reduce clipping. Backward dives ease into the launch and take longer to settle. When diving off a ledge, the character stays extended until landing. Hold a direction through landing to move into a walk or run.
- Dive firing follows the timing of recent shots with the same weapon in normal play. The game still checks whether it can fire.
- With Weapon Throw 0.41.3, hold aim and press your throw button during a slide. The arm draws back beside your head, releases the gun at the fastest part of the swing and follows through across your body, even in Focus.
- Fixed lingering animations that could leave you stuck in a dive pose, keep the slide playing as you ran or hold the gun arm in place after a throw.
- The controller diagnostics in `vise.log` show which controller VISE detects and how the mod handled a press of the slide button.

### Known issues

- One player reported that Circle on a DualSense did not start a slide even though Ctrl worked. The cause is unknown. Check `vise.log` for the controller name and whether VISE registered the press.
- Some picked-up guns, including the Klose K17, can leave the hand without a visible arm swing during a slide. With detailed Slide logging enabled, look for “throw arm not guided” in `vise.log`.

## 0.36.0

- Open car doors stop the slide, also when you meet only a part of the door or its edge. Before, you could slide into them.

## 0.35.0

- The gun arm stays in front of your chest instead of going through your back, and the gun lies in the hand the right way.

## 0.34.0

- The gun points at what is under the crosshair. Without aiming you hold it forward.
- The view follows you down, so you are no longer cut off by the lower edge of the picture. This can be switched off.

## 0.33.0

- If you stumble into someone and slide, you slide properly instead of gliding along upright.

## 0.32.0

- Any key or controller button can be the slide key. Choose it by pressing it, also while the game is paused.
- Focus in a slide uses up the Focus meter. This can be switched off.

## 0.31.0

First release.
