import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rxdart/rxdart.dart';
import 'package:sti_sync/features/profile/models/student_activity_attendance.dart';
import 'package:sti_sync/features/profile/models/student_attendance_record.dart';
import 'package:sti_sync/features/profile/repositories/student_attendance_repository.dart';
import 'package:sti_sync/features/profile/viewmodels/student_attendance_history_viewmodel.dart';
import 'attendance_fixtures.dart';

void main() {
  final student = historyStudent();
  final now = DateTime(2026, 11, 12, 12);
  List<StudentActivityAttendance> build(
          {List<StudentAttendanceRecord> records = const [],
          Map<String, dynamic> event = const {},
          DateTime? at,
          Set<String> assigned = const {}}) =>
      StudentAttendanceHistoryViewModel.buildHistory(
          StudentAttendanceData(
              events: [historyEvent(extra: event)],
              records: records,
              assignedEventIds: assigned),
          student,
          [],
          at ?? now);
  StudentAttendanceRecord scan(String gate,
          {String status = 'Present', bool flagged = false}) =>
      StudentAttendanceRecord(
        id: gate,
        eventId: 'event',
        sessionId: 'morning',
        gateType: gate,
        status: status,
        scannedAt: DateTime(2026, 11, 12, gate == 'Time-Out' ? 11 : 9),
        isFlagged: flagged,
      );

  test(
      'participant activities appear before any scan and future sessions stay upcoming',
      () {
    final history = build(at: DateTime(2026, 11, 12, 8));
    expect(history, hasLength(1));
    expect(history.single.records, isEmpty);
    expect(history.single.status, StudentAttendanceStatus.upcoming);
  });
  test(
      'no-scan closed attendance is absent; missing required time-out is incomplete',
      () {
    expect(build().single.status, StudentAttendanceStatus.absent);
    expect(build(records: [scan('Time-In')]).single.status,
        StudentAttendanceStatus.incomplete);
    expect(
        build(records: [scan('Time-In')], at: DateTime(2026, 11, 12, 10))
            .single
            .status,
        StudentAttendanceStatus.present);
  });
  test(
      'time-in and time-out complete a session, preserving late and flagged state',
      () {
    expect(build(records: [scan('Time-In'), scan('Time-Out')]).single.status,
        StudentAttendanceStatus.complete);
    expect(
        build(records: [scan('Time-In', status: 'Late'), scan('Time-Out')])
            .single
            .status,
        StudentAttendanceStatus.late);
    expect(build(records: [scan('Time-In', flagged: true)]).single.status,
        StudentAttendanceStatus.flagged);
    expect(build(records: [scan('Time-Out')]).single.status,
        StudentAttendanceStatus.incomplete);
  });
  test(
      'events without attendance and cancelled activities do not invent absence',
      () {
    expect(build(event: {'attendanceEnabled': false}).single.status,
        StudentAttendanceStatus.notRequired);
    expect(build(event: {'status': 'cancelled'}).single.status,
        StudentAttendanceStatus.cancelled);
    expect(
        build(event: {
          'sessions': [historySession(timeOut: false)]
        }, records: [
          scan('Time-In')
        ]).single.status,
        StudentAttendanceStatus.complete);
  });
  test(
      'unrelated activities excluded; recorded and assigned past participation retained',
      () {
    final unrelated = {
      'allStudents': false,
      'targetCourses': ['BSBA'],
      'targetYearLevels': ['1st Year']
    };
    expect(build(event: unrelated), isEmpty);
    expect(
        build(event: {...unrelated, 'isArchived': true}, assigned: {'event'}),
        hasLength(1));
    expect(
        build(
            event: {...unrelated, 'isVisible': false},
            records: [scan('Time-In')]),
        hasLength(1));
    expect(
        build(
            event: {'isDeleted': true},
            records: [scan('Time-In')],
            assigned: {'event'}),
        isEmpty);
  });
  test('members-only targeting respects the student organization', () {
    final event = historyEvent(
        extra: {'targetAudienceScope': 'members', 'hostingOrgId': 'it-guild'});
    final data = StudentAttendanceData(
        events: [event], records: const [], assignedEventIds: const {});
    expect(
        StudentAttendanceHistoryViewModel.buildHistory(data, student, [], now),
        isEmpty);
    expect(
        StudentAttendanceHistoryViewModel.buildHistory(
            data, student, ['it-guild'], now),
        hasLength(1));
  });
  test(
      'multi-session activities group records and preserve removed-session history',
      () {
    final result = build(event: {
      'sessions': [
        historySession(),
        historySession(id: 'tomorrow', date: '2026-11-13')
      ]
    }, records: [
      scan('Time-In'),
      scan('Time-Out')
    ]).single;
    expect(result.sessions, hasLength(2));
    expect(result.sessions.first.status, StudentAttendanceStatus.complete);
    expect(result.sessions.last.status, StudentAttendanceStatus.upcoming);
    expect(result.status, StudentAttendanceStatus.present);
    final removed = build(records: [
      const StudentAttendanceRecord(
          id: 'old',
          eventId: 'event',
          sessionId: 'old-session',
          sessionTitle: 'Old schedule',
          gateType: 'Time-In',
          status: 'Present')
    ]).single;
    expect(removed.sessions.last.title, 'Old schedule');
  });
  test('web summaries and missing timestamps never become fake gate scans', () {
    final summary = StudentAttendanceRecord.fromMap('web', {
      'eventId': 'event',
      'sessionId': 'morning',
      'checkIn': '9:00 AM',
      'checkOut': '11:00 AM',
      'status': 'Complete'
    });
    expect(summary.scannedAt, isNull);
    expect(summary.gateType, 'Summary');
    expect(build(records: [summary]).single.status,
        StudentAttendanceStatus.complete);
    final absent = StudentAttendanceRecord.fromMap(
        'absent', {'status': 'Absent', 'checkIn': 'Absent'});
    expect(absent.hasTimeIn, false);
    expect(StudentAttendanceRecord.fromMap('legacy', {'type': 'exit'}).gateType,
        'Time-Out');
  });
  test('schedule parsing supports AM/PM and overnight closing times', () {
    final start = StudentAttendanceHistoryViewModel.scheduleTime(
        '2026-11-12', '10:00 PM');
    expect(start, DateTime(2026, 11, 12, 22));
    expect(
        StudentAttendanceHistoryViewModel.scheduleTime('2026-11-12', '01:00',
            after: start),
        DateTime(2026, 11, 13, 1));
    expect(StudentAttendanceHistoryViewModel.scheduleTime('bad-date', '09:00'),
        isNull);
  });

  test(
      'repository streams real scanner paths, personal IDs, mirrors, legacy and assignments',
      () async {
    final db = FakeFirebaseFirestore();
    await db.doc('events/event').set(historyEventMap());
    await db
        .doc('activities/legacy')
        .set(historyEventMap(title: 'Legacy activity'));
    final scan = {
      'studentId': student.studentId,
      'eventId': 'event',
      'sessionId': 'morning',
      'gateType': 'time_in',
      'status': 'Present',
      'scannedAt': Timestamp.fromDate(DateTime(2026, 11, 12, 9))
    };
    await db.doc('events/event/attendance/in').set(scan);
    await db.doc('attendance/in-mirror').set(scan);
    await db
        .doc('events/event/attendance/other-person')
        .set({...scan, 'studentId': 'other-student'});
    await db.doc('events/event/flagged_attendance/flag').set({
      ...scan,
      'studentId': student.authUid,
      'gateType': 'time_out',
      'flagNote': 'Device error'
    });
    await db
        .doc('activities/legacy/attendance/legacy-in')
        .set({...scan, 'studentId': student.id, 'eventId': 'legacy'});
    await db
        .doc('attendance_logs/legacy-log')
        .set({...scan, 'eventId': 'legacy', 'gateType': 'time_out'});
    await db
        .doc('payables/assigned')
        .set({'studentSchoolId': student.studentId, 'eventId': 'event'});
    await db
        .doc('payables/unrelated')
        .set({'studentId': 'other-student', 'eventId': 'unrelated'});
    final stream = StudentAttendanceRepository(db)
        .watchHistory(student)
        .shareReplay(maxSize: 1);
    final keepAlive = stream.listen((_) {});
    addTearDown(keepAlive.cancel);
    final initial = await stream.first.timeout(const Duration(seconds: 5));
    expect(initial.events, hasLength(2));
    expect(initial.records, hasLength(4));
    expect(initial.records.any((record) => record.id.contains('other-person')),
        false);
    expect(initial.records.where((record) => record.isFlagged).single.flagNote,
        'Device error');
    expect(initial.assignedEventIds, {'event'});
    await db.doc('events/event/attendance/out').set({
      ...scan,
      'gateType': 'time_out',
      'scannedAt': Timestamp.fromDate(DateTime(2026, 11, 12, 11))
    });
    final update = await stream
        .firstWhere((data) => data.records.length == 5)
        .timeout(const Duration(seconds: 5));
    expect(update.records.any((record) => record.id.endsWith('/out')), true);
  });
}
