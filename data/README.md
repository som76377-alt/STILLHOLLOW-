# Game data

Keep balance and content definitions out of presentation scripts whenever practical.

Planned data domains:
- `economy/`: coin values, ledger rules and earning limits
- `rewards/`: shop catalogue, reward definitions and wheel tables
- `quests/`: daily, weekly and campaign objectives
- `progression/`: levels, mastery, unlocks and achievements

Use versioned JSON or Godot Resources with schema validation. Do not add unreviewed balance values as if they were final.
