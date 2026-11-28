/// Organization membership governance rules loaded from
/// Firestore `system_settings/organization_rules`.
class OrganizationRulesModel {
  /// Global cap on active organizations per student.
  /// `null` means Unlimited (`null`, `0`, or `<= 0` in Firestore).
  final int? maxTotalOrganizationsPerStudent;

  const OrganizationRulesModel({
    this.maxTotalOrganizationsPerStudent,
  });

  static const OrganizationRulesModel unlimited =
      OrganizationRulesModel(maxTotalOrganizationsPerStudent: null);

  bool get hasGlobalLimit => maxTotalOrganizationsPerStudent != null;

  /// Normalizes a Firestore limit field:
  /// `null`, `undefined`, `0`, or `<= 0` => `null` (Unlimited).
  /// Positive integer `>= 1` => active cap.
  static int? normalizeLimit(dynamic raw) {
    if (raw == null) return null;
    if (raw is int) return raw >= 1 ? raw : null;
    if (raw is num) {
      final value = raw.toInt();
      return value >= 1 ? value : null;
    }
    if (raw is String) {
      final value = int.tryParse(raw.trim());
      return (value != null && value >= 1) ? value : null;
    }
    return null;
  }

  factory OrganizationRulesModel.fromFirestore(Map<String, dynamic>? data) {
    if (data == null) return unlimited;
    return OrganizationRulesModel(
      maxTotalOrganizationsPerStudent:
          normalizeLimit(data['maxTotalOrganizationsPerStudent']),
    );
  }
}

/// Organization type definition loaded from Firestore `organization_types/{typeId}`.
class OrganizationTypeModel {
  final String id;
  final String name;
  final String code;

  /// Per-type cap on active organizations of this type per student.
  /// `null` means Unlimited (`null`, `0`, or `<= 0` in Firestore).
  final int? maxMembershipsPerStudent;

  const OrganizationTypeModel({
    required this.id,
    required this.name,
    this.code = '',
    this.maxMembershipsPerStudent,
  });

  bool get hasLimit => maxMembershipsPerStudent != null;

  factory OrganizationTypeModel.fromFirestore(
    Map<String, dynamic> data,
    String docId,
  ) {
    final rawName = (data['name'] as String?) ??
        (data['typeName'] as String?) ??
        (data['label'] as String?) ??
        docId;
    return OrganizationTypeModel(
      id: docId,
      name: rawName.trim().isNotEmpty ? rawName.trim() : docId,
      code: ((data['code'] as String?) ?? '').trim(),
      maxMembershipsPerStudent: OrganizationRulesModel.normalizeLimit(
        data['maxMembershipsPerStudent'],
      ),
    );
  }
}

/// Canonical resolved department info for a student (from `/students/{uid}`
/// with fallback resolution via `/courses` and `/departments`).
class ResolvedStudentDepartment {
  final String departmentId;
  final String departmentCode;
  final String departmentName;

  const ResolvedStudentDepartment({
    this.departmentId = '',
    this.departmentCode = '',
    this.departmentName = '',
  });

  bool get isEmpty =>
      departmentId.trim().isEmpty &&
      departmentCode.trim().isEmpty &&
      departmentName.trim().isEmpty;

  String get displayLabel {
    if (departmentName.trim().isNotEmpty) return departmentName.trim();
    if (departmentCode.trim().isNotEmpty) return departmentCode.trim();
    if (departmentId.trim().isNotEmpty) return departmentId.trim();
    return 'Unassigned';
  }
}
