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

Level 2 can become available in progression but has no playable content, so its
launch guards remain in place. Level 3 onward are catalog entries for policy
ordering, not sprint content or milestone implementation.
