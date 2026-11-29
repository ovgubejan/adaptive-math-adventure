# Level progression, Sprint 1

The app uses the stable prototype identity `temporary-child`, injected at bootstrap.
Progression is stored separately per child in SharedPreferences and contains level
states and processed session IDs. Existing result and adaptive-progress keys and
schemas are unchanged. Those older stores are still shared across the browser
profile: multiple real children must not use this wiring until the family team
supplies durable child IDs and the result, adaptive history and parent views are
migrated and scoped. The prototype recovery associates existing unscoped history
with the temporary child; unscoped recovery is disabled by default and is explicitly enabled only for that identity. Agree on legacy ownership before migrating real profiles.
Register the new child-data key with the family module's reset, export and restore
mechanisms when that branch is integrated.

A session result is saved, then adaptive assessment is saved, then progression
is saved. On startup and before the next session, recovery evaluates saved
results missing from adaptive history and applies the latest saved assessment
if progression missed it. Saving progression stores the processed session ID and
state in one preference value. The completed-session screen also offers retry for failed result, assessment,
or progression writes, and stops before subsequent writes when result saving fails. SharedPreferences does not provide transactions or
cross-tab concurrency; do not run simultaneous sessions against the same child.
If the result itself cannot be saved and the app terminates before assessment is
saved, no durable evidence exists to recover.

Level 2 can become available in progression but has no playable content; its launch
guards remain in place. Level 3 onward are catalog entries for policy ordering,
not sprint content or milestone implementation.
