# Changelog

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
