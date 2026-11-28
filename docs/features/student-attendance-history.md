# Student attendance history

Settings > Attendance & Clearance History opens `/attendance-history`. The screen follows the app's Inter typography, STI blue/navy/yellow palette, gradient overview, and rounded white cards.

This is read-only. An activity appears when the student matches its published participant targeting, has an event-linked payable/QR assignment, or has a personal attendance record. Activities without scans and completed/archived participation are included. Recorded participation survives a change to the student's current eligibility. Soft-deleted and unrelated activities are excluded.

The repository streams events/activities, personal assignments, and personal attendance. Canonical scanner writes are `/events/{eventId}/attendance` and `/events/{eventId}/flagged_attendance`. Legacy activity subcollections and root attendance, flagged_attendance, and attendance_logs are supported. Queries match the official student number, profile ID, and Auth UID using studentId. Concrete per-event queries avoid collection-group index deployment; read cost grows with the number of known activities. No school-wide attendance or student roster is downloaded.

The view model groups records by activity/session, deduplicates mirrored scans, and preserves web check-in/check-out summaries and flag notes. Missing timestamps never become a scan made now. Required missing scans are derived from closed session windows or official completion; future sessions are never marked absent. Derived statuses never write attendance, penalties, or clearance decisions. Query failures show retry rather than an empty history. Status calculations refresh every minute and when data changes.

Offline scans appear after the scanner uploads them. This page reads cloud records and the Firestore client's available cache; it does not access another scanner device's pending local queue.

## Validation

Run `flutter test --no-pub test/features/profile` and `dart analyze lib/features/profile lib/shared/providers/providers.dart lib/core/constants/firestore_paths.dart test/features/profile`.

Ten data/repository tests cover participant eligibility, archived assignments, deleted/unrelated exclusion, canonical/legacy paths, all personal identity aliases, mirrored scans, live updates, time-in/out, flags, absence, edited schedules, AM/PM, and overnight windows. Three widget tests cover the actual screen, expandable records, filtering, narrow widths with 1.4x text, empty state, and retry. The rendered screen is inspected using `build/attendance-history-preview.png`. The tests use an in-memory Firestore implementation and no live student records.

A broader test attempt also found failures outside this change: the event lifecycle test hardcodes 2026-10-10 but expects Upcoming, and the scanner timing test expects Late from its existing fixture configuration. Debug tests requiring native/live Firebase initialization were not used as the completion check for this feature.

// AGENT-UPDATED: 2026-11-12 — Participant-based history and canonical scanner reads.
