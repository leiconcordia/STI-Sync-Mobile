class OrganizationMemberModel {
  final String id; // organization_members document ID
  final String organizationId;
  final String organizationName;
  final String organizationAcronym;
  final String organizationTypeId;
  final String organizationTypeName;
  final bool isOrganizationActive;
  final String? logoUrl;
  final String role; // "Member", "President", "Secretary", etc.
  final bool isOfficer;
  final String? officerId; // organization_officers document ID if officer
  final String? appointmentStatus; // "pending_acceptance" | "accepted" | "declined"
  final String status; // "active" | "pending_removal" | "pending" | "removed" | "rejected" | "inactive"

  const OrganizationMemberModel({
    required this.id,
    required this.organizationId,
    required this.organizationName,
    required this.organizationAcronym,
    this.organizationTypeId = '',
    this.organizationTypeName = '',
    this.isOrganizationActive = true,
    this.logoUrl,
    required this.role,
    required this.isOfficer,
    this.officerId,
    this.appointmentStatus,
    this.status = 'active',
  });

  String get normalizedStatus => status.trim().toLowerCase();

  bool get isPending => normalizedStatus == 'pending';
  bool get isActive => normalizedStatus == 'active';
  bool get isPendingRemoval => normalizedStatus == 'pending_removal';
  bool get isOfficerPendingAcceptance =>
      appointmentStatus?.trim().toLowerCase() == 'pending_acceptance';
  bool get isConfirmedOfficer =>
      isOfficer &&
      !isOfficerPendingAcceptance &&
      appointmentStatus?.trim().toLowerCase() != 'declined';

  /// Matches Web's exact active membership rule for counting against
  /// global and per-organization-type caps:
  /// - Includes only `active` and `pending_removal`
  /// - Excludes `removed`, `rejected`, `inactive`, `pending`, and archived/deleted orgs.
  bool get countsTowardMembershipLimit =>
      isOrganizationActive && (isActive || isPendingRemoval);

  String get initials {
    if (organizationAcronym.isNotEmpty) {
      return organizationAcronym.length > 2
          ? organizationAcronym.substring(0, 2).toUpperCase()
          : organizationAcronym.toUpperCase();
    }
    if (organizationName.isNotEmpty) {
      final words = organizationName.trim().split(RegExp(r'\s+'));
      if (words.length >= 2) {
        return '${words[0][0]}${words[1][0]}'.toUpperCase();
      }
      return organizationName.substring(0, 2).toUpperCase();
    }
    return 'ORG';
  }
}
