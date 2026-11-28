import 'package:cloud_firestore/cloud_firestore.dart';

/// A personal gate scan or an aggregated web attendance row.
class StudentAttendanceRecord {
  final String id;
  final String eventId;
  final String? eventTitle;
  final String? sessionId;
  final String? sessionTitle;
  final String gateType;
  final String status;
  final DateTime? scannedAt;
  final String? checkIn;
  final String? checkOut;
  final bool isFlagged;
  final String? flagNote;
  final String? schoolYear;
  final String? semester;
  final String? semesterId;

  const StudentAttendanceRecord({
    required this.id,
    required this.eventId,
    this.eventTitle,
    this.sessionId,
    this.sessionTitle,
    required this.gateType,
    required this.status,
    this.scannedAt,
    this.checkIn,
    this.checkOut,
    this.isFlagged = false,
    this.flagNote,
    this.schoolYear,
    this.semester,
    this.semesterId,
  });

  static DateTime? parseDate(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  factory StudentAttendanceRecord.fromFirestore(DocumentSnapshot doc,
      {bool flagged = false}) {
    final parent = doc.reference.parent.parent;
    return StudentAttendanceRecord.fromMap(
        doc.reference.path, doc.data() as Map<String, dynamic>? ?? {},
        fallbackEventId: parent?.id ?? '', flagged: flagged);
  }

  factory StudentAttendanceRecord.fromMap(String id, Map<String, dynamic> data,
      {String fallbackEventId = '', bool flagged = false}) {
    String? text(Object? value) =>
        value == null || value.toString().trim().isEmpty
            ? null
            : value.toString().trim();
    final rawGate =
        (text(data['gateType'] ?? data['type']) ?? '').toLowerCase();
    final gate = rawGate.contains('out') || rawGate == 'exit'
        ? 'Time-Out'
        : rawGate.contains('in') || rawGate == 'entry'
            ? 'Time-In'
            : 'Summary';
    final isFlagged = flagged ||
        data['isFlagged'] == true ||
        text(data['flagReason']) != null ||
        text(data['status'])?.toLowerCase() == 'flagged';
    return StudentAttendanceRecord(
      id: id,
      eventId: text(data['eventId']) ?? fallbackEventId,
      eventTitle: text(data['eventTitle'] ??
          data['eventName'] ??
          data['event'] ??
          data['title']),
      sessionId: text(data['sessionId']),
      sessionTitle: text(data['sessionTitle'] ?? data['sessionName']),
      gateType: gate,
      status: text(data['status']) ?? (isFlagged ? 'Flagged' : 'Present'),
      scannedAt: parseDate(data['scannedAt'] ??
          data['flaggedAt'] ??
          data['createdAt'] ??
          data['timestamp'] ??
          data['serverTimestamp']),
      checkIn: text(data['checkIn']),
      checkOut: text(data['checkOut']),
      isFlagged: isFlagged,
      flagNote:
          text(data['flagNote'] ?? data['flagReason'] ?? data['flaggedReason']),
      schoolYear: text(data['schoolYear'] ?? data['academicYear']),
      semester: text(data['semester']),
      semesterId: text(data['semesterId']),
    );
  }

  bool get isAbsent => status.toLowerCase() == 'absent';
  bool get isLate => status.toLowerCase() == 'late';
  bool get hasTimeIn =>
      !isAbsent &&
      (gateType == 'Time-In' ||
          _hasTime(checkIn) ||
          status.toLowerCase() == 'complete');
  bool get hasTimeOut =>
      !isAbsent &&
      (gateType == 'Time-Out' ||
          _hasTime(checkOut) ||
          status.toLowerCase() == 'complete');
  static bool _hasTime(String? value) =>
      value != null &&
      !['', '—', '-', 'absent', 'n/a'].contains(value.toLowerCase());

  /// Mirrored root scans share a timestamp; records with unknown dates stay separate.
  String get deduplicationKey => scannedAt == null
      ? id
      : '$eventId|$sessionId|$gateType|${scannedAt!.microsecondsSinceEpoch}|$status|$isFlagged|$checkIn|$checkOut';
}
