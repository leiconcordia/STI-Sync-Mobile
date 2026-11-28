import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:rxdart/rxdart.dart';
import '../../../core/constants/firestore_paths.dart';
import '../../../core/exceptions/app_exception.dart';
import '../../auth/models/student_model.dart';
import '../../events/models/event_model.dart';
import '../models/student_activity_attendance.dart';
import '../models/student_attendance_record.dart';

class StudentAttendanceRepository {
  final FirebaseFirestore _firestore;
  StudentAttendanceRepository(this._firestore);

  /// Streams personal assignments and scans, including activities with no scan.
  Stream<StudentAttendanceData> watchHistory(StudentModel student) {
    final ids = {student.id, student.authUid, student.studentId}
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toList();
    if (ids.isEmpty) {
      return Stream.value(const StudentAttendanceData(
          events: [], records: [], assignedEventIds: {}));
    }
    final events = Rx.combineLatest2(
      _firestore.collection(FirestorePaths.events).snapshots(),
      _firestore.collection(FirestorePaths.activities).snapshots(),
      (QuerySnapshot<Map<String, dynamic>> events,
          QuerySnapshot<Map<String, dynamic>> activities) {
        final docs = {
          for (final doc in events.docs) doc.id: doc,
          for (final doc in activities.docs) doc.id: doc
        };
        return docs.values.toList();
      },
    ).shareReplay(maxSize: 1);
    final assigned = Rx.combineLatestList([
      _firestore
          .collection(FirestorePaths.payables)
          .where('studentId', whereIn: ids)
          .snapshots(),
      _firestore
          .collection(FirestorePaths.payables)
          .where('studentSchoolId', whereIn: ids)
          .snapshots(),
    ]).map((snapshots) => snapshots
        .expand((snapshot) => snapshot.docs)
        .map((doc) => doc.data()['eventId'])
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toSet());

    Stream<List<StudentAttendanceRecord>> personalRecords(String path,
            {bool flagged = false}) =>
        _firestore
            .collection(path)
            .where('studentId', whereIn: ids)
            .snapshots()
            .map((snap) => snap.docs
                .map((doc) => StudentAttendanceRecord.fromFirestore(doc,
                    flagged: flagged))
                .toList());

    // Concrete paths need no collection-group index. Older participation remains
    // discoverable even after a student's course or organization changes.
    final nested = events
        .map((docs) {
          final paths = <String>{};
          for (final doc in docs) {
            if (EventModel.fromFirestore(doc).isDeleted) continue;
            paths.add(FirestorePaths.eventAttendance(doc.id));
            paths.add(FirestorePaths.eventFlaggedAttendance(doc.id));
            if (doc.reference.parent.id == FirestorePaths.activities) {
              paths.add('${doc.reference.path}/${FirestorePaths.attendance}');
              paths.add(
                  '${doc.reference.path}/${FirestorePaths.flaggedAttendance}');
            }
          }
          return paths.toList()..sort();
        })
        .distinct((a, b) => a.join('|') == b.join('|'))
        .switchMap((paths) => paths.isEmpty
            ? Stream.value(<StudentAttendanceRecord>[])
            : Rx.combineLatestList(paths.map((path) => personalRecords(path,
                    flagged: path.endsWith(FirestorePaths.flaggedAttendance))))
                .map((lists) => lists.expand((list) => list).toList()));

    final records = Rx.combineLatestList([
      nested,
      personalRecords(FirestorePaths.attendance),
      personalRecords(FirestorePaths.flaggedAttendance, flagged: true),
      personalRecords(FirestorePaths.attendanceLogs),
    ]).map((lists) {
      final unique = <String, StudentAttendanceRecord>{};
      for (final record in lists.expand((list) => list)) {
        unique.putIfAbsent(record.deduplicationKey, () => record);
      }
      return unique.values.toList();
    });
    return Rx.combineLatest3(
      events,
      assigned,
      records,
      (docs, Set<String> assignments, List<StudentAttendanceRecord> records) =>
          StudentAttendanceData(
        events: docs.map(EventModel.fromFirestore).toList(),
        records: records,
        assignedEventIds: assignments,
      ),
    ).onErrorResume((error, stack) => Stream.error(
        AppException(
          code: error is FirebaseException ? error.code : 'attendance-history',
          message:
              'Attendance history could not be loaded. Check your connection and try again.',
        ),
        stack));
  }
}
