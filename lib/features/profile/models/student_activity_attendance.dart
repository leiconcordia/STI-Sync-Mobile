import '../../events/models/event_model.dart';
import 'student_attendance_record.dart';

enum StudentAttendanceStatus {
  upcoming('Upcoming'),
  pending('Not recorded'),
  present('Present'),
  complete('Complete'),
  late('Late'),
  incomplete('Incomplete'),
  absent('Absent'),
  flagged('Needs review'),
  notRequired('Not required'),
  cancelled('Cancelled');

  final String label;
  const StudentAttendanceStatus(this.label);
}

class StudentAttendanceData {
  final List<EventModel> events;
  final List<StudentAttendanceRecord> records;
  final Set<String> assignedEventIds;
  const StudentAttendanceData(
      {required this.events,
      required this.records,
      required this.assignedEventIds});
}

class StudentSessionAttendance {
  final String id;
  final String title;
  final DateTime? scheduledAt;
  final bool requiresTimeOut;
  final List<StudentAttendanceRecord> records;
  final StudentAttendanceStatus status;
  const StudentSessionAttendance(
      {required this.id,
      required this.title,
      this.scheduledAt,
      required this.requiresTimeOut,
      required this.records,
      required this.status});
}

class StudentActivityAttendance {
  final EventModel event;
  final List<StudentSessionAttendance> sessions;
  final StudentAttendanceStatus status;
  const StudentActivityAttendance(
      {required this.event, required this.sessions, required this.status});
  List<StudentAttendanceRecord> get records =>
      sessions.expand((session) => session.records).toList();
  bool get hasAttendance => records.any(
      (record) => !record.isAbsent && !record.isFlagged && record.hasTimeIn);
  String get academicPeriod => [
        if (event.schoolYear.trim().isNotEmpty)
          'A.Y. ${event.schoolYear.trim()}',
        if (event.semester?.trim().isNotEmpty == true) event.semester!.trim(),
      ].join(' · ');
}
