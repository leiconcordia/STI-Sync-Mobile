import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sti_sync/core/theme/app_colors.dart';
import 'package:sti_sync/shared/providers/providers.dart';
import 'package:sti_sync/features/profile/widgets/profile_header.dart';
import 'package:sti_sync/features/profile/widgets/profile_info_card.dart';
import 'package:sti_sync/features/profile/widgets/profile_danger_card.dart';
import 'package:sti_sync/features/profile/widgets/edit_profile_sheet.dart';
import 'package:sti_sync/features/organizations/widgets/join_organization_sheet.dart';
import 'package:sti_sync/features/organizations/widgets/organization_detail_sheet.dart';
import 'package:sti_sync/features/organizations/models/organization_member_model.dart';
import 'package:sti_sync/core/utils/date_formatter.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  String _formatDate(String dateString) {
    return formatAppDate(dateString, fallback: dateString.isEmpty ? '—' : dateString);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authViewModelProvider);
    final student = authState.student;

    if (student == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    // Hide scrollbar but allow scrolling
    return Scaffold(
      backgroundColor: AppColors.background,
      body: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: SingleChildScrollView(
          child: Column(
            children: [
              ProfileHeader(
                student: student,
                onEditProfile: () {
                  showModalBottomSheet(
                    context: context,
                    useRootNavigator: true,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    builder: (_) => EditProfileSheet(student: student),
                  );
                },
              ),
              
              // We need padding to clear the overlapping buttons from header
              // The buttons are position -24 from bottom, they are around 48px tall
              const SizedBox(height: 48),
              
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24.0),
                child: Column(
                  children: [
                    ProfileInfoCard(
                      title: 'Personal Information',
                      children: [
                        ProfileInfoRow(
                          icon: Icons.person_outline,
                          label: 'Full Name',
                          value: '${student.firstName} ${student.middleName} ${student.lastName}'.replaceAll('  ', ' ').trim(),
                        ),
                        ProfileInfoRow(
                          icon: Icons.calendar_today_outlined,
                          label: 'Date of Birth',
                          value: _formatDate(student.dateOfBirth),
                        ),
                        ProfileInfoRow(
                          icon: Icons.person_outline,
                          label: 'Sex',
                          value: student.sex,
                        ),
                        ProfileInfoRow(
                          icon: Icons.phone_outlined,
                          label: 'Contact',
                          value: '+63 ${student.contactNumber}',
                        ),
                        ProfileInfoRow(
                          icon: Icons.email_outlined,
                          label: 'Email',
                          value: student.email,
                          isLast: true,
                          isLink: true,
                        ),
                      ],
                    ),
                    
                    ProfileInfoCard(
                      title: 'Academic Information',
                      children: [
                        ProfileInfoRow(
                          icon: Icons.credit_card_outlined,
                          label: 'Student ID',
                          value: student.studentId,
                        ),
                        ProfileInfoRow(
                          icon: Icons.menu_book_outlined,
                          label: 'Course',
                          value: student.courseCode.isNotEmpty ? student.courseCode : student.courseId,
                        ),
                        ProfileInfoRow(
                          icon: Icons.layers_outlined,
                          label: 'Year Level',
                          value: student.yearLevel,
                        ),
                        ProfileInfoRow(
                          icon: Icons.groups_outlined,
                          label: 'Section',
                          value: student.section,
                        ),
                        ProfileInfoRow(
                          icon: Icons.business_outlined,
                          label: 'Department',
                          value: student.departmentName.isNotEmpty ? student.departmentName : student.departmentId,
                        ),
                        ProfileInfoRow(
                          icon: Icons.account_balance_outlined,
                          label: 'School Year',
                          value: '${student.schoolYear} · ${student.semester == '1st Semester' ? '1st Sem' : '2nd Sem'}',
                          isLast: true,
                        ),
                      ],
                    ),
                    
                    // Real Organizations from Firestore
                    Consumer(
                      builder: (context, ref, _) {
                        final orgsAsync = ref.watch(myOrganizationsProvider);

                        return orgsAsync.when(
                          data: (orgs) {
                            final orgChildren = <Widget>[];

                            if (orgs.isEmpty) {
                              orgChildren.add(
                                const Padding(
                                  padding: EdgeInsets.all(16.0),
                                  child: Text(
                                    'No organization memberships yet.',
                                    style: TextStyle(color: Colors.grey, fontSize: 14),
                                  ),
                                ),
                              );
                            } else {
                              for (var i = 0; i < orgs.length; i++) {
                                final org = orgs[i];
                                orgChildren.add(_OrgRow(org: org));
                                orgChildren.add(
                                  const Divider(
                                    height: 1,
                                    thickness: 1,
                                    color: Color(0xFFF0F0F0),
                                  ),
                                );
                              }
                            }

                            // Join Organization button at bottom
                            orgChildren.add(
                              InkWell(
                                onTap: () {
                                  showModalBottomSheet(
                                    context: context,
                                    useRootNavigator: true,
                                    isScrollControlled: true,
                                    backgroundColor: Colors.transparent,
                                    builder: (_) => const JoinOrganizationSheet(),
                                  );
                                },
                                child: const Padding(
                                  padding: EdgeInsets.all(16.0),
                                  child: Row(
                                    children: [
                                      Icon(Icons.add, color: AppColors.primary, size: 20),
                                      SizedBox(width: 8),
                                      Text(
                                        'Join Organization',
                                        style: TextStyle(
                                          color: AppColors.primary,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );

                            return ProfileInfoCard(
                              title: 'My Organizations',
                              trailing: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppColors.primary,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  '${orgs.length}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              children: orgChildren,
                            );
                          },
                          loading: () => ProfileInfoCard(
                            title: 'My Organizations',
                            children: const [
                              Padding(
                                padding: EdgeInsets.all(16.0),
                                child: Center(
                                  child: SizedBox(
                                    height: 20,
                                    width: 20,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          error: (_, __) => ProfileInfoCard(
                            title: 'My Organizations',
                            children: const [
                              Padding(
                                padding: EdgeInsets.all(16.0),
                                child: Text(
                                  'Unable to load organizations.',
                                  style: TextStyle(color: Colors.grey, fontSize: 14),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),

                    // Certificates & Credentials Card
                    Consumer(
                      builder: (context, ref, _) {
                        final certsAsync = ref.watch(myCertificatesStreamProvider);
                        final count = certsAsync.asData?.value.length ?? 0;

                        return ProfileInfoCard(
                          title: 'Certificates & Credentials',
                          trailing: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFE5A100),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '$count',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          children: [
                            InkWell(
                              onTap: () => context.push('/certificates'),
                              child: Padding(
                                padding: const EdgeInsets.all(16.0),
                                child: Row(
                                  children: [
                                    const Icon(Icons.workspace_premium_outlined, color: Color(0xFFE5A100), size: 24),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          const Text(
                                            'View Earned Certificates',
                                            style: TextStyle(
                                              color: AppColors.primaryDark,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 14,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            count > 0
                                                ? '$count verified certificate${count > 1 ? 's' : ''} ready to download'
                                                : 'No event certificates issued yet',
                                            style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const Icon(Icons.chevron_right, color: Colors.grey),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    
                    // Attendance & Event History Card
                    Consumer(
                      builder: (context, ref, _) {
                        final historyAsync = ref.watch(myAttendanceHistoryStreamProvider);
                        final count = historyAsync.asData?.value.length ?? 0;

                        return ProfileInfoCard(
                          title: 'Attendance & Clearance History',
                          trailing: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.primary,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '$count',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          children: [
                            InkWell(
                              onTap: () => context.push('/attendance-history'),
                              child: Padding(
                                padding: const EdgeInsets.all(16.0),
                                child: Row(
                                  children: [
                                    const Icon(Icons.history_edu_outlined, color: AppColors.primary, size: 24),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          const Text(
                                            'View Attendance Records',
                                            style: TextStyle(
                                              color: AppColors.primaryDark,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 14,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            count > 0
                                                ? '$count participant activit${count == 1 ? 'y' : 'ies'}'
                                                : 'View activity status and session attendance',
                                            style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const Icon(Icons.chevron_right, color: Colors.grey),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),

                    ProfileDangerCard(
                      onLogOut: () {
                        ref.read(authViewModelProvider.notifier).logout();
                      },
                    ),
                    
                    const SizedBox(height: 24),

                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OrgRow extends StatelessWidget {
  final OrganizationMemberModel org;

  const _OrgRow({required this.org});

  @override
  Widget build(BuildContext context) {
    Color badgeBgColor;
    Color badgeTextColor;
    String badgeText;

    if (org.isPending) {
      badgeBgColor = const Color(0xFFFFF3E0);
      badgeTextColor = Colors.amber.shade900;
      badgeText = 'Pending Approval';
    } else if (org.isPendingRemoval) {
      badgeBgColor = Colors.orange.shade50;
      badgeTextColor = Colors.orange.shade900;
      badgeText = 'Pending Removal';
    } else if (org.isOfficer) {
      badgeBgColor = AppColors.accentPurple;
      badgeTextColor = Colors.white;
      badgeText = 'Officer: ${org.role}';
    } else {
      badgeBgColor = AppColors.primaryDark;
      badgeTextColor = AppColors.secondary;
      badgeText = 'Member';
    }

    return InkWell(
      onTap: () {
        OrganizationDetailSheet.show(
          context,
          organizationId: org.organizationId,
        );
      },
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Row(
          children: [
            CircleAvatar(
              radius: 20,
              backgroundColor:
                  org.isOfficer ? AppColors.accentPurple : AppColors.primary,
              child: Text(
                org.initials,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    org.organizationName,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: AppColors.primaryDark,
                      fontSize: 15,
                    ),
                  ),
                  if (org.organizationAcronym.isNotEmpty)
                    Text(
                      org.organizationAcronym,
                      style: const TextStyle(color: Colors.grey, fontSize: 13),
                    ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: badgeBgColor,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                badgeText,
                style: TextStyle(
                  color: badgeTextColor,
                  fontWeight: FontWeight.bold,
                  fontSize: 11,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
