import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sti_sync/core/theme/app_colors.dart';
import 'package:sti_sync/core/theme/app_text_styles.dart';
import 'package:sti_sync/core/utils/currency_formatter.dart';
import 'package:sti_sync/core/utils/date_formatter.dart';
import 'package:sti_sync/features/events/models/event_model.dart';
import 'package:sti_sync/features/organizations/models/officer_appointment_model.dart';
import 'package:sti_sync/features/organizations/widgets/officer_appointment_sheet.dart';
import 'package:sti_sync/shared/providers/providers.dart';

enum AppNotificationType { officerAppointment, announcement, activity, payable }

class AppNotificationItem {
  final String id;
  final String title;
  final String subtitle;
  final AppNotificationType type;
  final DateTime? timestamp;
  final String? eventId;
  final OfficerAppointmentModel? appointment;
  final String? firestoreNotificationId;
  final bool isFirestoreRead;
  final bool isActionRequired;

  const AppNotificationItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.type,
    this.timestamp,
    this.eventId,
    this.appointment,
    this.firestoreNotificationId,
    this.isFirestoreRead = false,
    this.isActionRequired = false,
  });
}

final readNotificationIdsProvider = StateProvider<Set<String>>((ref) => {});

final appNotificationsProvider = Provider<List<AppNotificationItem>>((ref) {
  final pendingAppointments =
      ref.watch(pendingOfficerAppointmentsProvider).valueOrNull ?? [];
  final firestoreNotifs =
      ref.watch(studentFirestoreNotificationsProvider).valueOrNull ?? [];
  final announcements = ref.watch(announcementsStreamProvider).valueOrNull ?? [];
  final events = ref.watch(eventsStreamProvider).valueOrNull ?? [];
  final payables = ref.watch(payablesStreamProvider).valueOrNull ?? [];

  final items = <AppNotificationItem>[];
  final pendingByOfficerId = <String, OfficerAppointmentModel>{
    for (final a in pendingAppointments) a.id: a,
  };
  final coveredOfficerIds = <String>{};

  // 1. Live Firestore student notifications (e.g. officer appointment offers, web access grants)
  for (final n in firestoreNotifs) {
    final officerDocId = (n.metadata['officerDocId'] as String?)?.trim() ??
        (n.isOfficerAppointment ? n.resourceId : '');
    final matchingPending = officerDocId.isNotEmpty
        ? pendingByOfficerId[officerDocId]
        : null;
    if (matchingPending != null) {
      coveredOfficerIds.add(matchingPending.id);
    }

    items.add(AppNotificationItem(
      id: 'fs_${n.id}',
      title: n.title.isNotEmpty ? n.title : 'Officer Appointment',
      subtitle: n.message.isNotEmpty
          ? n.message
          : (n.targetOrgName ?? 'Tap to view details'),
      type: AppNotificationType.officerAppointment,
      timestamp: n.createdAt ?? matchingPending?.appointedAt,
      appointment: matchingPending,
      firestoreNotificationId: n.id,
      isFirestoreRead: n.isRead && matchingPending == null,
      isActionRequired: matchingPending != null,
    ));
  }

  // 2. Ensure any pending appointment without a matching notification doc still surfaces
  for (final appt in pendingAppointments) {
    if (coveredOfficerIds.contains(appt.id)) continue;
    items.add(AppNotificationItem(
      id: 'appt_${appt.id}',
      title: 'Officer Appointment Offer',
      subtitle:
          'Appointed as ${appt.roleName} of ${appt.organizationName} by ${appt.appointedByName}. Tap to accept or decline.',
      type: AppNotificationType.officerAppointment,
      timestamp: appt.appointedAt,
      appointment: appt,
      isFirestoreRead: false,
      isActionRequired: true,
    ));
  }

  for (final a in announcements) {
    items.add(AppNotificationItem(
      id: 'ann_${a.id}',
      title: a.title.isNotEmpty ? a.title : 'New Announcement',
      subtitle: a.content.isNotEmpty ? a.content : (a.organizationName ?? 'SAS Announcement'),
      type: AppNotificationType.announcement,
      timestamp: a.createdAt,
    ));
  }

  for (final e in events) {
    if (e.isArchived || e.isDeleted || e.isEffectivelyCancelled) continue;
    final status = e.mobileStatus;
    if (status == MobileEventDisplayStatus.upcoming ||
        status == MobileEventDisplayStatus.ongoing) {
      items.add(AppNotificationItem(
        id: 'act_${e.id}',
        title: e.title,
        subtitle: status == MobileEventDisplayStatus.ongoing
            ? 'Ongoing Activity • ${e.displayDate}'
            : 'Upcoming Activity • ${e.displayDate}',
        type: AppNotificationType.activity,
        timestamp: e.updatedAt,
        eventId: e.id,
      ));
    }
  }

  for (final p in payables) {
    if (!p.isPending) continue;
    items.add(AppNotificationItem(
      id: 'pay_${p.id}',
      title: p.label,
      subtitle:
          '${p.isOverdue ? 'Overdue' : 'Pending'} • ${formatCurrency(p.remainingBalance)}',
      type: AppNotificationType.payable,
      timestamp: p.updatedAt ?? p.createdAt,
    ));
  }

  items.sort((a, b) {
    // Pin actionable pending officer appointments at the top
    if (a.isActionRequired != b.isActionRequired) {
      return a.isActionRequired ? -1 : 1;
    }
    if (a.timestamp == null && b.timestamp == null) return 0;
    if (a.timestamp == null) return 1;
    if (b.timestamp == null) return -1;
    return b.timestamp!.compareTo(a.timestamp!);
  });

  return items;
});

final unreadNotificationCountProvider = Provider<int>((ref) {
  final items = ref.watch(appNotificationsProvider);
  final readIds = ref.watch(readNotificationIdsProvider);
  return items
      .where((item) =>
          item.isActionRequired ||
          (!item.isFirestoreRead && !readIds.contains(item.id)))
      .length;
});

class NotificationsBottomSheet extends ConsumerWidget {
  const NotificationsBottomSheet({super.key});

  static void show(BuildContext context) {
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const NotificationsBottomSheet(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(appNotificationsProvider);
    final readIds = ref.watch(readNotificationIdsProvider);
    final unreadCount = items
        .where((i) =>
            i.isActionRequired ||
            (!i.isFirestoreRead && !readIds.contains(i.id)))
        .length;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.75,
      ),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 5,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Text(
                      'Notifications',
                      style: AppTextStyles.h2.copyWith(
                        color: AppColors.primaryDark,
                        fontSize: 20,
                      ),
                    ),
                    if (unreadCount > 0) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.error,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '$unreadCount',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (unreadCount > 0)
                  TextButton(
                    onPressed: () {
                      final repo = ref.read(organizationRepositoryProvider);
                      for (final item in items) {
                        if (item.firestoreNotificationId != null &&
                            !item.isFirestoreRead &&
                            !item.isActionRequired) {
                          repo.markFirestoreNotificationRead(
                            item.firestoreNotificationId!,
                          );
                        }
                      }
                      ref.read(readNotificationIdsProvider.notifier).state = {
                        ...readIds,
                        ...items
                            .where((e) => !e.isActionRequired)
                            .map((e) => e.id),
                      };
                    },
                    child: const Text(
                      'Mark all read',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Center(
                  child: Column(
                    children: [
                      Icon(
                        Icons.notifications_none_rounded,
                        size: 48,
                        color: Colors.grey.shade400,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'No Notifications',
                        style: AppTextStyles.bodyLarge.copyWith(
                          color: AppColors.primaryDark,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'You are all caught up.',
                        style: AppTextStyles.labelSmall.copyWith(
                          color: Colors.grey,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final item = items[index];
                    final isUnread = item.isActionRequired ||
                        (!item.isFirestoreRead && !readIds.contains(item.id));
                    return _buildNotificationTile(context, ref, item, isUnread);
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildNotificationTile(
    BuildContext context,
    WidgetRef ref,
    AppNotificationItem item,
    bool isUnread,
  ) {
    final IconData icon;
    final Color color;
    switch (item.type) {
      case AppNotificationType.officerAppointment:
        icon = Icons.workspace_premium_rounded;
        color = AppColors.accentPurple;
        break;
      case AppNotificationType.announcement:
        icon = Icons.campaign_rounded;
        color = AppColors.primary;
        break;
      case AppNotificationType.activity:
        icon = Icons.event_available_rounded;
        color = Colors.teal.shade700;
        break;
      case AppNotificationType.payable:
        icon = Icons.account_balance_wallet_rounded;
        color = Colors.orange.shade800;
        break;
    }

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () {
        if (!item.isActionRequired) {
          final current = ref.read(readNotificationIdsProvider);
          ref.read(readNotificationIdsProvider.notifier).state = {
            ...current,
            item.id,
          };
          if (item.firestoreNotificationId != null && !item.isFirestoreRead) {
            ref
                .read(organizationRepositoryProvider)
                .markFirestoreNotificationRead(item.firestoreNotificationId!);
          }
        }
        final rootNav = Navigator.of(context, rootNavigator: true);
        Navigator.of(context).pop();
        if (item.type == AppNotificationType.officerAppointment &&
            item.appointment != null) {
          OfficerAppointmentSheet.show(rootNav.context, item.appointment!);
        } else if (item.type == AppNotificationType.activity &&
            item.eventId != null) {
          context.pushNamed(
            'eventDetail',
            pathParameters: {'eventId': item.eventId!},
          );
        } else if (item.type == AppNotificationType.payable) {
          context.goNamed('payables');
        }
      },
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isUnread
              ? AppColors.primary.withValues(alpha: 0.05)
              : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isUnread
                ? AppColors.primary.withValues(alpha: 0.25)
                : Colors.grey.shade200,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 18, color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          item.title,
                          style: AppTextStyles.bodyMedium.copyWith(
                            color: AppColors.primaryDark,
                            fontWeight: FontWeight.bold,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (item.isActionRequired)
                        Container(
                          margin: const EdgeInsets.only(left: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.accentPurple,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            'Respond',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        )
                      else if (isUnread)
                        Container(
                          width: 8,
                          height: 8,
                          margin: const EdgeInsets.only(left: 6),
                          decoration: const BoxDecoration(
                            color: AppColors.error,
                            shape: BoxShape.circle,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    item.subtitle,
                    style: AppTextStyles.labelSmall.copyWith(
                      color: AppColors.textSecondary,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (item.timestamp != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      formatAppDateTime(item.timestamp!),
                      style: AppTextStyles.labelSmall.copyWith(
                        color: Colors.grey.shade500,
                        fontSize: 10.5,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
