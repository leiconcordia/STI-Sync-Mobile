import 'package:cloud_firestore/cloud_firestore.dart';

class StudentNotificationModel {
  final String id;
  final String recipientRole;
  final String type;
  final String category;
  final String title;
  final String message;
  final String resourceId;
  final String resourceType;
  final String? targetOrgId;
  final String? targetOrgName;
  final bool isRead;
  final bool isUrgent;
  final DateTime? createdAt;
  final Map<String, dynamic> metadata;

  const StudentNotificationModel({
    required this.id,
    required this.recipientRole,
    required this.type,
    required this.category,
    required this.title,
    required this.message,
    required this.resourceId,
    required this.resourceType,
    this.targetOrgId,
    this.targetOrgName,
    this.isRead = false,
    this.isUrgent = false,
    this.createdAt,
    this.metadata = const {},
  });

  bool get isOfficerAppointment => type == 'officer_appointment';

  static DateTime? _parseTimestamp(dynamic raw) {
    if (raw == null) return null;
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    if (raw is String) return DateTime.tryParse(raw);
    return null;
  }

  factory StudentNotificationModel.fromFirestore(
    Map<String, dynamic> data,
    String docId,
  ) {
    final rawMeta = data['metadata'];
    return StudentNotificationModel(
      id: docId,
      recipientRole: ((data['recipientRole'] as String?) ?? '').trim(),
      type: ((data['type'] as String?) ?? '').trim(),
      category: ((data['category'] as String?) ?? 'system').trim(),
      title: ((data['title'] as String?) ?? 'Notification').trim(),
      message: ((data['message'] as String?) ?? '').trim(),
      resourceId: ((data['resourceId'] as String?) ?? '').trim(),
      resourceType: ((data['resourceType'] as String?) ?? 'system').trim(),
      targetOrgId: (data['targetOrgId'] as String?)?.trim(),
      targetOrgName: (data['targetOrgName'] as String?)?.trim(),
      isRead: data['isRead'] == true,
      isUrgent: data['isUrgent'] == true,
      createdAt: _parseTimestamp(data['createdAt']),
      metadata: rawMeta is Map
          ? Map<String, dynamic>.from(rawMeta)
          : const {},
    );
  }
}
