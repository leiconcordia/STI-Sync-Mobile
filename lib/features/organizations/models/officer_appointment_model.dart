import 'package:cloud_firestore/cloud_firestore.dart';

class OfficerAppointmentModel {
  final String id;
  final String organizationId;
  final String organizationName;
  final String organizationAcronym;
  final String? memberDocId;
  final String roleId;
  final String roleName;
  final String studentId;
  final String studentName;
  final String email;
  final String? authUid;
  final bool hasWebPortalAccess;
  final bool isActive;
  final String appointmentStatus; // 'pending_acceptance' | 'accepted' | 'declined'
  final String? appointedByUid;
  final String appointedByName;
  final String? appointedByEmail;
  final DateTime? appointedAt;
  final DateTime? acceptedAt;
  final DateTime? declinedAt;
  final String? declineReason;
  final List<String> adviserRecipientTokens;

  const OfficerAppointmentModel({
    required this.id,
    required this.organizationId,
    required this.organizationName,
    this.organizationAcronym = '',
    this.memberDocId,
    required this.roleId,
    required this.roleName,
    required this.studentId,
    required this.studentName,
    required this.email,
    this.authUid,
    this.hasWebPortalAccess = false,
    this.isActive = true,
    this.appointmentStatus = 'accepted',
    this.appointedByUid,
    this.appointedByName = 'Club Adviser',
    this.appointedByEmail,
    this.appointedAt,
    this.acceptedAt,
    this.declinedAt,
    this.declineReason,
    this.adviserRecipientTokens = const [],
  });

  bool get isPendingAcceptance =>
      isActive && appointmentStatus == 'pending_acceptance';

  bool get isAccepted => isActive && appointmentStatus == 'accepted';

  bool get isDeclined => appointmentStatus == 'declined';

  static DateTime? _parseTimestamp(dynamic raw) {
    if (raw == null) return null;
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    if (raw is String) return DateTime.tryParse(raw);
    return null;
  }

  factory OfficerAppointmentModel.fromFirestore(
    Map<String, dynamic> data,
    String docId, {
    String? fallbackOrgName,
    String? fallbackOrgAcronym,
    List<String> extraAdviserTokens = const [],
  }) {
    final orgId = ((data['organizationId'] as String?) ??
            (data['organization_id'] as String?) ??
            '')
        .trim();
    final rawOrgName = ((data['organizationName'] as String?) ?? '').trim();
    final orgName = rawOrgName.isNotEmpty
        ? rawOrgName
        : (fallbackOrgName != null && fallbackOrgName.trim().isNotEmpty
            ? fallbackOrgName.trim()
            : 'Student Organization');

    final rawRoleName = ((data['roleName'] as String?) ??
            (data['position'] as String?) ??
            (data['role'] as String?) ??
            '')
        .trim();
    final roleId = ((data['roleId'] as String?) ?? '').trim();
    final resolvedRoleName = rawRoleName.isNotEmpty
        ? rawRoleName
        : (roleId.isNotEmpty ? roleId : 'Officer');

    final rawStatus = ((data['appointmentStatus'] as String?) ?? '')
        .trim()
        .toLowerCase();
    // Legacy records without appointmentStatus default to 'accepted'
    final status = rawStatus.isNotEmpty ? rawStatus : 'accepted';

    final appointedByUid = (data['appointedByUid'] as String?)?.trim();
    final appointedByEmail = (data['appointedByEmail'] as String?)?.trim();
    final rawAppointedByName = (data['appointedByName'] as String?)?.trim();

    final tokens = <String>{
      if (orgId.isNotEmpty) 'adviser:${orgId.toLowerCase()}',
      if (appointedByUid != null && appointedByUid.isNotEmpty)
        appointedByUid.toLowerCase(),
      if (appointedByEmail != null && appointedByEmail.isNotEmpty)
        appointedByEmail.toLowerCase(),
      ...extraAdviserTokens
          .map((t) => t.trim().toLowerCase())
          .where((t) => t.isNotEmpty),
    }.toList();

    return OfficerAppointmentModel(
      id: docId,
      organizationId: orgId,
      organizationName: orgName,
      organizationAcronym: (fallbackOrgAcronym ?? '').trim(),
      memberDocId: (data['memberDocId'] as String?)?.trim(),
      roleId: roleId,
      roleName: resolvedRoleName,
      studentId: ((data['studentId'] as String?) ??
              (data['student_id'] as String?) ??
              '')
          .trim(),
      studentName: ((data['studentName'] as String?) ?? '').trim(),
      email: ((data['email'] as String?) ?? '').trim(),
      authUid: (data['authUid'] as String?)?.trim(),
      hasWebPortalAccess: data['hasWebPortalAccess'] != false,
      isActive: data['isActive'] != false,
      appointmentStatus: status,
      appointedByUid: appointedByUid,
      appointedByName: (rawAppointedByName != null && rawAppointedByName.isNotEmpty)
          ? rawAppointedByName
          : 'Club Adviser',
      appointedByEmail: appointedByEmail,
      appointedAt:
          _parseTimestamp(data['appointedAt']) ?? _parseTimestamp(data['createdAt']),
      acceptedAt: _parseTimestamp(data['acceptedAt']),
      declinedAt: _parseTimestamp(data['declinedAt']),
      declineReason: (data['declineReason'] as String?)?.trim(),
      adviserRecipientTokens: tokens,
    );
  }
}
