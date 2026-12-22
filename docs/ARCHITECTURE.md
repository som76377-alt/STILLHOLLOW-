# Architecture

## Technology
- Godot 4.7.2 stable
- GDScript
- Android ARM64 debug APK for the first target
- No third-party runtime dependencies in the initial foundation

## Boundaries

### App and presentation
- `scenes/app/`: boot and application shell.
- `scenes/screens/`: full-screen views such as home, study, shop and inventory.
- `scenes/components/`: reusable interface components.
- `scripts/app/` and `scripts/ui/`: navigation and presentation behavior.

### Game systems
- `scripts/systems/`: session tracking, economy, rewards, quests, inventory and progression.
- `scripts/core/`: shared services and small reusable primitives.
- `scripts/data/`: loading, validation and access to data definitions.
- `data/`: editable definitions for economy, quests, rewards and progression.

### World and assets
- `scenes/worlds/` and `scenes/dungeons/`: explorable spaces and dungeon scenes.
- `assets/`: source and production assets, grouped by domain.

### Platform boundary
- `scripts/platform/android/`: Android-specific integrations and adapters.
- Core game rules should not directly depend on Android-only APIs. Any usage access, app-state signals, notifications or background services must be isolated behind an adapter with a documented permission and fallback path.

## Session-recording model

The eventual session system should persist timestamped events rather than trusting a single in-memory countdown. At minimum, distinguish:
- scheduled session window
- active elapsed time
- known interruptions
- user-reported interruption / unavailable time
- study objective and completion report
- recall or mastery evidence

A background timer or app-usage signal is evidence about device activity, not proof of attention. Physical book study needs a different evidence path.

## Persistence

Use a versioned local save format. Keep save-data models separate from UI nodes. Add migration tests before changing the save schema after real user progress exists.

## Testing

- Unit/system tests for economy and progression rules.
- Session-timeline tests for pauses, app restarts, time-zone changes and interruptions.
- Headless smoke test for the boot scene.
- Android CI export for packaging.
- Physical-device checks for touch input, lifecycle behavior, notifications, battery use and background operation.
