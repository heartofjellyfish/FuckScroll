# Working with Qi

- Before changing design, interaction, copy, or store assets, read [Qi’s design preferences](Documentation/QI-PREFERENCES.md). For visual assets and marketing copy, also read `/Users/qliu/metronome/AppStore/brand-preferences.md`.
- Carry over the principles across Qi’s apps. Treat the duck, comic art, exact colors, and specific control placements as decisions for this app. Follow the latest explicit feedback for the surface being changed.
- When Qi approves a new direction, update the relevant preference with its scope and an example. Treat one-off experiments as provisional until confirmed.
- The README and older product decision entries describe earlier prototypes. Verify current product behavior against the shipping code and release state before designing, testing, or making a store claim.
- After validating a working Duck on Duty app change, build and install the signed Debug version on Qi’s paired iPhone whenever it is available. Use a build number newer than the last device build. Confirm installation in the handoff, or report the specific blocker if the phone is unavailable.
- When checking a build for installation, inspect its asset compiler log for write failures (including `BOMStreamFlush` and `No space left on device`). Run `swift Scripts/verify_artwork.swift /path/to/ScrollStopper.app` on the final bundle. Xcode can return success for a partially written catalog, and button-only UI tests can pass with missing illustrations.
