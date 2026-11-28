import 'package:cloud_firestore/cloud_firestore.dart';
import '../services/organization_eligibility_evaluator.dart';
import 'organization_rules_model.dart';

/// Represents an organization in Firestore (`/organizations/{organizationId}`).
/// Synced with STI Sync Web Organization Maintenance schema (multi-department
/// scope + organization type reference + archive/delete lifecycle flags).
class OrganizationModel {
  final String id;
  final String name;
  final String acronym;
  final String description;
  final String departmentId; // Legacy fallback: 'cross-departmental' or first dept ID
  final String departmentName; // Legacy denormalized department title
  final String departmentCode; // Legacy denormalized department code (e.g., 'IT', 'HM')
  final String scope; // 'departmental' | 'cross-departmental'
  final bool? isCrossDepartmentalFlag; // Explicit Firestore `isCrossDepartmental`
  final List<String> allowedDepartmentIds; // Target /departments doc IDs (empty when cross-dept)
  final List<String> allowedDepartmentNames; // Denormalized allowed department names
  final List<String> allowedDepartmentCodes; // Denormalized allowed department codes
  final List<String> allowedCourseIds; // Target course IDs if scoped
  final String typeId; // FK -> /organization_types/{typeId}
  final String typeName; // Denormalized org type label (e.g., 'Academic', 'Sports')
  final String academicYear;
  final String semester;
  final String status; // 'active' | 'inactive' | 'suspended'
  final bool isArchived;
  final bool isDeleted;
  final int memberCount;
  final String? logoUrl;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const OrganizationModel({
    required this.id,
    required this.name,
    required this.acronym,
    required this.description,
    required this.departmentId,
    this.departmentName = '',
    this.departmentCode = '',
    required this.scope,
    this.isCrossDepartmentalFlag,
    required this.allowedDepartmentIds,
    this.allowedDepartmentNames = const [],
    this.allowedDepartmentCodes = const [],
    required this.allowedCourseIds,
    this.typeId = '',
    this.typeName = '',
    required this.academicYear,
    required this.semester,
    required this.status,
    this.isArchived = false,
    this.isDeleted = false,
    required this.memberCount,
    this.logoUrl,
    this.createdAt,
    this.updatedAt,
  });

  static bool isCrossDepartmentalLegacyToken(String? value) {
    final normalized = (value ?? '').trim().toLowerCase();
    return normalized == 'cross-departmental' ||
        normalized == 'all' ||
        normalized == 'campus-wide' ||
        normalized == 'college-wide';
  }

  /// True ONLY when:
  /// 1. `isCrossDepartmental === true`, OR
  /// 2. `scope === 'cross-departmental'`, OR
  /// 3. `allowedDepartmentIds` is empty AND legacy `departmentId`/`departmentName`/`departmentCode`
  ///    is `'cross-departmental'`, `'all'`, `'campus-wide'`, `'college-wide'`, or all empty.
  bool get isCrossDepartmental {
    if (isCrossDepartmentalFlag == true) return true;
    if (scope.trim().toLowerCase() == 'cross-departmental') return true;

    if (allowedDepartmentIds.isEmpty) {
      if (isCrossDepartmentalLegacyToken(departmentId) ||
          isCrossDepartmentalLegacyToken(departmentName) ||
          isCrossDepartmentalLegacyToken(departmentCode)) {
        return true;
      }

      final allLegacyEmpty = departmentId.trim().isEmpty &&
          departmentName.trim().isEmpty &&
          departmentCode.trim().isEmpty &&
          allowedDepartmentCodes.isEmpty &&
          allowedDepartmentNames.isEmpty;
      if (allLegacyEmpty) return true;
    }

    return false;
  }

  bool get isDepartmental => !isCrossDepartmental;

  bool get isActiveForMembership =>
      status.trim().toLowerCase() == 'active' && !isArchived && !isDeleted;

  /// Canonical list of allowed `/departments` IDs.
  /// Returns empty for cross-departmental organizations.
  /// Falls back to `[departmentId]` when `allowedDepartmentIds` is empty on a departmental org.
  List<String> get effectiveAllowedDepartmentIds {
    if (isCrossDepartmental) return const [];
    if (allowedDepartmentIds.isNotEmpty) return allowedDepartmentIds;
    final legacyId = departmentId.trim();
    if (legacyId.isNotEmpty && !isCrossDepartmentalLegacyToken(legacyId)) {
      return [legacyId];
    }
    return const [];
  }

  /// Canonical list of allowed department codes (with legacy fallback).
  List<String> get effectiveAllowedDepartmentCodes {
    if (isCrossDepartmental) return const [];
    if (allowedDepartmentCodes.isNotEmpty) return allowedDepartmentCodes;
    final legacyCode = departmentCode.trim();
    if (legacyCode.isNotEmpty && !isCrossDepartmentalLegacyToken(legacyCode)) {
      return [legacyCode];
    }
    return const [];
  }

  /// Canonical list of allowed department names (with legacy fallback).
  List<String> get effectiveAllowedDepartmentNames {
    if (isCrossDepartmental) return const [];
    if (allowedDepartmentNames.isNotEmpty) return allowedDepartmentNames;
    final legacyName = departmentName.trim();
    if (legacyName.isNotEmpty && !isCrossDepartmentalLegacyToken(legacyName)) {
      return [legacyName];
    }
    return const [];
  }

  /// Display chips/labels for eligible departments.
  /// Prefers short codes (e.g., `['IT', 'HM']`), then names, then IDs.
  List<String> get displayDepartments {
    if (isCrossDepartmental) return const ['Cross-Departmental'];
    if (effectiveAllowedDepartmentCodes.isNotEmpty) {
      return effectiveAllowedDepartmentCodes;
    }
    if (effectiveAllowedDepartmentNames.isNotEmpty) {
      return effectiveAllowedDepartmentNames;
    }
    if (effectiveAllowedDepartmentIds.isNotEmpty) {
      return effectiveAllowedDepartmentIds;
    }
    return const ['Departmental'];
  }

  /// Compact summary string for cards & messages (e.g., `"Cross-Departmental"` or `"IT, HM"`).
  String get displayDepartmentSummary => displayDepartments.join(', ');

  /// Full human-readable department names (falling back to codes/summary).
  List<String> get displayFullDepartmentNames {
    if (isCrossDepartmental) return const ['Cross-Departmental'];
    if (effectiveAllowedDepartmentNames.isNotEmpty) {
      return effectiveAllowedDepartmentNames;
    }
    return displayDepartments;
  }

  /// Checks if a student is eligible to join based on exact multi-department matching.
  bool isStudentEligible(
    String? studentDeptId,
    String? studentDeptName, {
    String? studentDeptCode,
  }) {
    return OrganizationEligibilityEvaluator.isDepartmentEligible(
      organization: this,
      studentDepartment: ResolvedStudentDepartment(
        departmentId: studentDeptId ?? '',
        departmentCode: studentDeptCode ?? '',
        departmentName: studentDeptName ?? '',
      ),
    );
  }

  OrganizationModel copyWith({
    String? typeName,
    List<String>? allowedDepartmentNames,
    List<String>? allowedDepartmentCodes,
  }) {
    return OrganizationModel(
      id: id,
      name: name,
      acronym: acronym,
      description: description,
      departmentId: departmentId,
      departmentName: departmentName,
      departmentCode: departmentCode,
      scope: scope,
      isCrossDepartmentalFlag: isCrossDepartmentalFlag,
      allowedDepartmentIds: allowedDepartmentIds,
      allowedDepartmentNames: allowedDepartmentNames ?? this.allowedDepartmentNames,
      allowedDepartmentCodes: allowedDepartmentCodes ?? this.allowedDepartmentCodes,
      allowedCourseIds: allowedCourseIds,
      typeId: typeId,
      typeName: typeName ?? this.typeName,
      academicYear: academicYear,
      semester: semester,
      status: status,
      isArchived: isArchived,
      isDeleted: isDeleted,
      memberCount: memberCount,
      logoUrl: logoUrl,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  static List<String> _parseStringList(dynamic raw) {
    if (raw is! List) return const [];
    final seen = <String>{};
    final result = <String>[];
    for (final item in raw) {
      if (item == null) continue;
      final value = item.toString().trim();
      if (value.isNotEmpty && seen.add(value)) {
        result.add(value);
      }
    }
    return result;
  }

  factory OrganizationModel.fromFirestore(
    Map<String, dynamic> data,
    String docId,
  ) {
    DateTime? parseDate(dynamic value) {
      if (value == null) return null;
      if (value is Timestamp) return value.toDate();
      if (value is String) return DateTime.tryParse(value);
      return null;
    }

    final isCrossExplicit = data['isCrossDepartmental'] is bool
        ? data['isCrossDepartmental'] as bool
        : null;
    final allowedDeptIds = _parseStringList(data['allowedDepartmentIds']);
    final allowedDeptNames = _parseStringList(data['allowedDepartmentNames']);
    final allowedDeptCodes = _parseStringList(data['allowedDepartmentCodes']);

    final rawDeptId = ((data['departmentId'] as String?) ??
            (data['department'] as String?) ??
            '')
        .trim();
    final rawDeptName = ((data['departmentName'] as String?) ??
            (data['department_name'] as String?) ??
            (data['department'] as String?) ??
            '')
        .trim();
    final rawDeptCode = ((data['departmentCode'] as String?) ??
            (data['department_code'] as String?) ??
            '')
        .trim();

    final explicitScope = ((data['scope'] as String?) ?? '').trim();
    final String resolvedScope;
    if (explicitScope.isNotEmpty) {
      resolvedScope = explicitScope;
    } else if (isCrossExplicit == true) {
      resolvedScope = 'cross-departmental';
    } else if (allowedDeptIds.isNotEmpty ||
        allowedDeptCodes.isNotEmpty ||
        allowedDeptNames.isNotEmpty) {
      resolvedScope = 'departmental';
    } else if (rawDeptId.isNotEmpty &&
        !isCrossDepartmentalLegacyToken(rawDeptId)) {
      resolvedScope = 'departmental';
    } else {
      resolvedScope = 'cross-departmental';
    }

    final rawName = (data['name'] as String?) ??
        (data['organizationName'] as String?) ??
        'Organization';
    final rawAcronym = (data['acronym'] as String?) ??
        (data['code'] as String?) ??
        (rawName.trim().length >= 2
            ? rawName.trim().substring(0, 2).toUpperCase()
            : 'ORG');

    final typeId = ((data['typeId'] as String?) ??
            (data['organizationTypeId'] as String?) ??
            '')
        .trim();
    final typeName = ((data['typeName'] as String?) ??
            (data['organizationTypeName'] as String?) ??
            (data['type'] as String?) ??
            '')
        .trim();

    return OrganizationModel(
      id: docId,
      name: rawName,
      acronym: rawAcronym,
      description: data['description'] as String? ?? '',
      departmentId: rawDeptId,
      departmentName: rawDeptName,
      departmentCode: rawDeptCode,
      scope: resolvedScope,
      isCrossDepartmentalFlag: isCrossExplicit,
      allowedDepartmentIds: allowedDeptIds,
      allowedDepartmentNames: allowedDeptNames,
      allowedDepartmentCodes: allowedDeptCodes,
      allowedCourseIds: _parseStringList(data['allowedCourseIds']),
      typeId: typeId,
      typeName: typeName,
      academicYear: data['academicYear'] as String? ?? '',
      semester: data['semester'] as String? ?? '',
      status: data['status'] as String? ?? 'active',
      isArchived: data['isArchived'] == true || data['archived'] == true,
      isDeleted: data['isDeleted'] == true || data['deleted'] == true,
      memberCount: (data['memberCount'] as num?)?.toInt() ?? 0,
      logoUrl: (data['logoUrl'] as String?) ?? (data['logo'] as String?),
      createdAt: parseDate(data['createdAt']),
      updatedAt: parseDate(data['updatedAt']),
    );
  }
}
