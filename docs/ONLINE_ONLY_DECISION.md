# Decision: Sebetsa is online-only

Status: decided for the pilot; revisit after pilot feedback.

**Facts (verified):** there is no service worker, no offline cache and no
local write queue in the codebase. Every action needs a live connection to
Supabase. Attendance clock-in/out in particular fails without a connection.

**Decision:** Sebetsa does **not** claim offline support. Product copy, sales
material and onboarding must say a working internet connection is required.

**Why not offline now:** offline clock-in needs a durable queue, server-side
reconciliation of device time vs server time, conflict rules (the one-record-per-
shift unique index would reject replays), and anti-tamper decisions. Doing this
half-way would create exactly the attendance-integrity problems the system is
designed to prevent.

**What we do instead:** clear error messages on network failure (friendly
errors exist for already-clocked-in/recorded), a supervisor-entered correction
path with audit trail (attendance_corrections), and the global error boundary.

**Revisit trigger:** pilot sites with poor connectivity reporting lost
clock-ins. Then design an offline attendance queue as its own project with its
own tests.
