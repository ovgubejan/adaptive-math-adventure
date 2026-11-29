# Level progression and family integration

Each family profile receives a persisted random child ID, including profiles
created by earlier family builds. Result, adaptive history and progression keys
are scoped by that ID. Older unscoped prototype keys remain separate and are not
assigned to a profile. A family-wide deletion removes all local keys as before.

The active child's three storage records participate in family reset and trash
restore. Reset, restore and deletion are serialized with session finalization.
A reset invalidates the generation captured at session start, so a late retry
cannot restore old data. The app reloads the progression and history views after
family data operations. Simultaneous browser tabs and cross-process writes are
not coordinated by this in-process gate.

Level 2 contains a provisional counting question bank and becomes playable after
Level 1 completion. Levels 3 onward remain placeholders; milestone rules are
not implemented.
