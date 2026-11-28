import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rxdart/rxdart.dart';
import '../../auth/models/student_model.dart';
import '../../events/models/event_model.dart';
import '../models/student_activity_attendance.dart';
import '../models/student_attendance_record.dart';
import '../repositories/student_attendance_repository.dart';

enum AttendanceHistoryFilter { all, recorded, noRecords }

class StudentAttendanceHistoryViewModel
    extends StateNotifier<AttendanceHistoryFilter> {
  final StudentAttendanceRepository _repository;
  StudentAttendanceHistoryViewModel(this._repository)
      : super(AttendanceHistoryFilter.all);

  void selectFilter(AttendanceHistoryFilter filter) => state = filter;

  /// Re-evaluate window-based statuses without re-reading Firestore each minute.
  Stream<List<StudentActivityAttendance>> watchHistory(
          StudentModel student, List<String> orgIds) =>
      Rx.combineLatest2(
          _repository.watchHistory(student),
          Stream.periodic(const Duration(minutes: 1), (_) => DateTime.now())
              .startWith(DateTime.now()),
          (StudentAttendanceData data, DateTime now) =>
              buildHistory(data, student, orgIds, now));

  static List<StudentActivityAttendance> buildHistory(
      StudentAttendanceData data,
      StudentModel student,
      List<String> orgIds,
      DateTime now) {
    final byEvent = <String, List<StudentAttendanceRecord>>{};
    for (final record in data.records) {
      byEvent.putIfAbsent(record.eventId, () => []).add(record);
    }
    final history = <StudentActivityAttendance>[];
    for (final event in data.events) {
      if (event.isDeleted) continue;
      final records = byEvent[event.id] ?? [];
      final targeted = event.isVisibleNow(now) &&
          event.isStudentEligible(student, studentOrgIds: orgIds);
      if (!targeted &&
          records.isEmpty &&
          !data.assignedEventIds.contains(event.id)) {
        continue;
      }
      final schedules = event.sessions.isEmpty
          ? [
              EventSessionModel(
                id: '${event.id}-main',
                title: 'Main session',
                date: event.date ?? '',
                startTime: event.startTime ?? '',
                endTime: event.endTime ?? '',
                timeInOpen: '',
                timeInClose: '',
                hasTimeOut: false,
              )
            ]
          : event.sessions;
      final grouped = <String, List<StudentAttendanceRecord>>{};
      for (final record in records) {
        final id = record.sessionId == null ||
                record.sessionId!.isEmpty ||
                record.sessionId == '${event.id}-main'
            ? schedules.first.id
            : record.sessionId!;
        grouped.putIfAbsent(id, () => []).add(record);
      }
      final sessions = <StudentSessionAttendance>[];
      for (final session in schedules) {
        final entries = grouped.remove(session.id) ?? [];
        sessions.add(_session(event, session, entries, now));
      }
      // Keep older scans even when a schedule has been edited or removed.
      for (final entry in grouped.entries) {
        final title = entry.value
            .map((record) => record.sessionTitle)
            .whereType<String>()
            .firstOrNull;
        sessions.add(_session(
            event,
            EventSessionModel(
                id: entry.key,
                title: title ?? 'Recorded session',
                date: '',
                startTime: '',
                endTime: '',
                timeInOpen: '',
                timeInClose: '',
                hasTimeOut: false),
            entry.value,
            now));
      }
      history.add(StudentActivityAttendance(
          event: event, sessions: sessions, status: _activityStatus(sessions)));
    }
    history
        .sort((a, b) => b.event.startDateTime.compareTo(a.event.startDateTime));
    return history;
  }

  static StudentSessionAttendance _session(
      EventModel event,
      EventSessionModel session,
      List<StudentAttendanceRecord> records,
      DateTime now) {
    final entries = records.toList()
      ..sort((a, b) => (a.scannedAt ?? DateTime(1970))
          .compareTo(b.scannedAt ?? DateTime(1970)));
    final start = scheduleTime(session.date, session.startTime);
    final end = scheduleTime(session.date, session.endTime, after: start);
    final closeIn =
        scheduleTime(session.date, session.timeInClose, after: start) ?? end;
    final closeOut =
        scheduleTime(session.date, session.timeOutClose ?? '', after: start) ??
            end;
    final hasIn = entries.any((record) => record.hasTimeIn);
    final hasOut = entries.any((record) => record.hasTimeOut);
    final late = entries.any((record) => record.isLate);
    final closed =
        event.isCompleted || (closeIn != null && now.isAfter(closeIn));
    final outClosed =
        event.isCompleted || (closeOut != null && now.isAfter(closeOut));
    final StudentAttendanceStatus status;
    if (entries.any((record) => record.isFlagged)) {
      status = StudentAttendanceStatus.flagged;
    } else if (hasIn) {
      status = session.hasTimeOut && !hasOut && outClosed
          ? StudentAttendanceStatus.incomplete
          : late
              ? StudentAttendanceStatus.late
              : (!session.hasTimeOut || hasOut)
                  ? StudentAttendanceStatus.complete
                  : StudentAttendanceStatus.present;
    } else if (hasOut) {
      status = StudentAttendanceStatus.incomplete;
    } else if (event.isEffectivelyCancelled) {
      status = StudentAttendanceStatus.cancelled;
    } else if (!event.attendanceEnabled) {
      status = StudentAttendanceStatus.notRequired;
    } else if (entries.any((record) => record.isAbsent) || closed) {
      status = StudentAttendanceStatus.absent;
    } else if (start != null && now.isBefore(start)) {
      status = StudentAttendanceStatus.upcoming;
    } else {
      status = StudentAttendanceStatus.pending;
    }
    return StudentSessionAttendance(
        id: session.id,
        title: session.title.isEmpty ? 'Session' : session.title,
        scheduledAt: start,
        requiresTimeOut: session.hasTimeOut,
        records: entries,
        status: status);
  }

  static StudentAttendanceStatus _activityStatus(
      List<StudentSessionAttendance> sessions) {
    final states = sessions.map((session) => session.status).toSet();
    if (states.length == 1) return states.first;
    if (states.contains(StudentAttendanceStatus.flagged)) {
      return StudentAttendanceStatus.flagged;
    }
    if (states.contains(StudentAttendanceStatus.incomplete)) {
      return StudentAttendanceStatus.incomplete;
    }
    if (states.contains(StudentAttendanceStatus.absent)) {
      return StudentAttendanceStatus.incomplete;
    }
    if (states.contains(StudentAttendanceStatus.pending) ||
        states.contains(StudentAttendanceStatus.upcoming)) {
      return sessions.any(
              (session) => session.records.any((record) => record.hasTimeIn))
          ? StudentAttendanceStatus.present
          : StudentAttendanceStatus.pending;
    }
    if (states.contains(StudentAttendanceStatus.late)) {
      return StudentAttendanceStatus.late;
    }
    return StudentAttendanceStatus.complete;
  }

  /// Parses the existing schedule formats; supports 24h, AM/PM and overnight end windows.
  static DateTime? scheduleTime(String date, String time, {DateTime? after}) {
    final day = DateTime.tryParse(date.trim());
    final match = RegExp(r'^(\d{1,2}):(\d{2})(?::\d{2})?\s*(AM|PM)?$',
            caseSensitive: false)
        .firstMatch(time.trim());
    if (day == null || match == null) return null;
    var hour = int.parse(match[1]!);
    final minute = int.parse(match[2]!);
    final meridiem = match[3]?.toUpperCase();
    if (minute > 59 || (meridiem == null ? hour > 23 : hour < 1 || hour > 12)) {
      return null;
    }
    if (meridiem != null) hour = hour % 12 + (meridiem == 'PM' ? 12 : 0);
    var result = DateTime(day.year, day.month, day.day, hour, minute);
    if (after != null && result.isBefore(after)) {
      result = result.add(const Duration(days: 1));
    }
    return result;
  }
}
