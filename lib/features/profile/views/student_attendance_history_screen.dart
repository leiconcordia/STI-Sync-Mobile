import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../shared/providers/providers.dart';
import '../models/student_activity_attendance.dart';
import '../viewmodels/student_attendance_history_viewmodel.dart';

class StudentAttendanceHistoryScreen extends ConsumerWidget {
  const StudentAttendanceHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(myAttendanceHistoryStreamProvider);
    final filter = ref.watch(attendanceHistoryViewModelProvider);
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        leading: IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () => context.pop()),
        title: Text('Attendance History',
            style:
                AppTextStyles.h2.copyWith(color: Colors.white, fontSize: 18)),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: history.when(
        loading: () => const Center(
            child: CircularProgressIndicator(color: AppColors.primary)),
        error: (_, __) => _Message(
          icon: Icons.cloud_off_rounded,
          title: 'Couldn’t load your attendance',
          message:
              'Check your connection and try again. Your attendance records have not been changed.',
          action: OutlinedButton.icon(
              onPressed: () {
                ref.invalidate(myOrganizationsProvider);
                ref.invalidate(myAttendanceHistoryStreamProvider);
              },
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Try again')),
        ),
        data: (activities) {
          final visible = activities
              .where((activity) => switch (filter) {
                    AttendanceHistoryFilter.all => true,
                    AttendanceHistoryFilter.recorded =>
                      activity.records.isNotEmpty,
                    AttendanceHistoryFilter.noRecords =>
                      activity.records.isEmpty,
                  })
              .toList();
          final groups = <String, List<StudentActivityAttendance>>{};
          for (final activity in visible) {
            final period = activity.academicPeriod.isEmpty
                ? 'Activity history'
                : activity.academicPeriod;
            groups.putIfAbsent(period, () => []).add(activity);
          }
          return RefreshIndicator(
            color: AppColors.primary,
            onRefresh: () async {
              ref.invalidate(myAttendanceHistoryStreamProvider);
              try {
                await ref.read(myAttendanceHistoryStreamProvider.future);
              } catch (_) {/* Render the retry state. */}
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 36),
              children: [
                _Overview(activities: activities),
                const SizedBox(height: 24),
                Text('My activities',
                    style: AppTextStyles.h2
                        .copyWith(color: AppColors.primaryDark, fontSize: 20)),
                const SizedBox(height: 4),
                Text(
                    'Your participant activities, attendance status, and session records.',
                    style: AppTextStyles.bodySmall
                        .copyWith(color: AppColors.textSecondary)),
                const SizedBox(height: 16),
                SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(children: [
                      for (final choice in AttendanceHistoryFilter.values)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(switch (choice) {
                              AttendanceHistoryFilter.all => 'All activities',
                              AttendanceHistoryFilter.recorded =>
                                'With records',
                              AttendanceHistoryFilter.noRecords => 'No records'
                            }),
                            selected: choice == filter,
                            showCheckmark: false,
                            onSelected: (_) => ref
                                .read(
                                    attendanceHistoryViewModelProvider.notifier)
                                .selectFilter(choice),
                            selectedColor: AppColors.secondary,
                            backgroundColor: AppColors.surface,
                            labelStyle: AppTextStyles.bodySmall.copyWith(
                                color: AppColors.primaryDark,
                                fontWeight: FontWeight.w700),
                            side: BorderSide(
                                color: choice == filter
                                    ? AppColors.secondary
                                    : AppColors.primary.withValues(alpha: .12)),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                    ])),
                const SizedBox(height: 18),
                Text('Scans recorded offline appear after the scanner syncs.',
                    style: AppTextStyles.labelSmall),
                const SizedBox(height: 12),
                if (activities.isEmpty)
                  const _Message(
                    icon: Icons.event_available_outlined,
                    title: 'No participant activities yet',
                    message:
                        'Activities will appear here when you are included as a participant. You don’t need to scan first.',
                  )
                else if (visible.isEmpty)
                  const _Message(
                    icon: Icons.filter_list_rounded,
                    title: 'No activities in this filter',
                    message:
                        'Choose All activities to see your full attendance history.',
                  ),
                for (final group in groups.entries) ...[
                  Padding(
                      padding: const EdgeInsets.only(bottom: 12, top: 4),
                      child: Row(children: [
                        const Icon(Icons.school_outlined,
                            color: AppColors.primary, size: 17),
                        const SizedBox(width: 8),
                        Expanded(
                            child: Text(group.key,
                                style: AppTextStyles.bodySmall.copyWith(
                                    color: AppColors.primaryDark,
                                    fontWeight: FontWeight.w700))),
                        Text('${group.value.length}',
                            style: AppTextStyles.labelSmall
                                .copyWith(color: AppColors.primary)),
                      ])),
                  for (final activity in group.value)
                    _ActivityCard(activity: activity),
                  const SizedBox(height: 12),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Overview extends StatelessWidget {
  final List<StudentActivityAttendance> activities;
  const _Overview({required this.activities});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [AppColors.primaryDark, AppColors.primary]),
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
                color: AppColors.primary.withValues(alpha: .18),
                blurRadius: 16,
                offset: const Offset(0, 8))
          ],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.fact_check_outlined,
              color: AppColors.secondary, size: 28),
          const SizedBox(height: 12),
          Text('Your activity attendance',
              style:
                  AppTextStyles.h2.copyWith(color: Colors.white, fontSize: 20)),
          const SizedBox(height: 6),
          Text('Keep track of every activity you’re part of.',
              style: AppTextStyles.bodySmall
                  .copyWith(color: Colors.white.withValues(alpha: .78))),
          const SizedBox(height: 22),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _Metric(value: activities.length, label: 'Activities'),
            _Metric(
                value: activities
                    .where((activity) => activity.hasAttendance)
                    .length,
                label: 'Attended'),
            _Metric(
                value: activities
                    .where((activity) => activity.records.isEmpty)
                    .length,
                label: 'No records'),
          ]),
        ]),
      );
}

class _Metric extends StatelessWidget {
  final int value;
  final String label;
  const _Metric({required this.value, required this.label});
  @override
  Widget build(BuildContext context) => Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('$value',
            style: AppTextStyles.h1.copyWith(
                color: AppColors.secondary,
                fontSize: 26,
                fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(label,
            style: AppTextStyles.bodySmall
                .copyWith(color: Colors.white.withValues(alpha: .85))),
      ]));
}

class _ActivityCard extends StatelessWidget {
  final StudentActivityAttendance activity;
  const _ActivityCard({required this.activity});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 14),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.primary.withValues(alpha: .08)),
            boxShadow: [
              BoxShadow(
                  color: AppColors.primaryDark.withValues(alpha: .035),
                  blurRadius: 10,
                  offset: const Offset(0, 3))
            ]),
        child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: PageStorageKey(activity.event.id),
              tilePadding: const EdgeInsets.all(16),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              iconColor: AppColors.primary,
              collapsedIconColor: AppColors.primary,
              title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(activity.event.title,
                        style: AppTextStyles.bodyLarge.copyWith(
                            color: AppColors.primaryDark,
                            fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    Text(activity.event.displayDate,
                        style: AppTextStyles.bodySmall
                            .copyWith(color: AppColors.textSecondary)),
                    if ((activity.event.customVenueName ??
                            activity.event.venueName ??
                            '')
                        .isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                          activity.event.customVenueName ??
                              activity.event.venueName!,
                          style: AppTextStyles.bodySmall
                              .copyWith(color: AppColors.textSecondary)),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _StatusBadge(status: activity.status),
                          if (activity.event.isArchived)
                            const _LifecycleBadge('Archived')
                          else if (activity.event.isEffectivelyCancelled)
                            const _LifecycleBadge('Cancelled')
                          else if (activity.event.isCompleted)
                            const _LifecycleBadge('Concluded'),
                        ]),
                    const SizedBox(height: 8),
                    Text(
                        '${activity.sessions.length} ${activity.sessions.length == 1 ? 'session' : 'sessions'} · Tap to view records',
                        style: AppTextStyles.labelSmall
                            .copyWith(color: AppColors.primary)),
                  ]),
              children: [
                for (final session in activity.sessions)
                  _SessionRecords(session: session)
              ],
            )),
      );
}

class _SessionRecords extends StatelessWidget {
  final StudentSessionAttendance session;
  const _SessionRecords({required this.session});
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: AppColors.background,
            borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(session.title,
              style: AppTextStyles.bodyMedium.copyWith(
                  fontWeight: FontWeight.w700, color: AppColors.primaryDark)),
          if (session.scheduledAt != null)
            Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(formatAppDateTime(session.scheduledAt),
                    style: AppTextStyles.labelSmall)),
          const SizedBox(height: 8),
          _StatusBadge(status: session.status),
          const SizedBox(height: 12),
          if (session.records.isEmpty)
            Text(
                switch (session.status) {
                  StudentAttendanceStatus.upcoming =>
                    'Attendance has not started yet.',
                  StudentAttendanceStatus.cancelled =>
                    'This activity was cancelled.',
                  StudentAttendanceStatus.notRequired =>
                    'Attendance is not required for this activity.',
                  StudentAttendanceStatus.absent =>
                    'No time-in was recorded before attendance closed.',
                  _ => 'No attendance recorded yet.',
                },
                style: AppTextStyles.bodySmall
                    .copyWith(color: AppColors.textSecondary)),
          for (final record in session.records) ...[
            if (record.gateType == 'Summary') ...[
              _RecordRow(
                  label: 'Time-in',
                  value: record.checkIn ?? 'Not recorded',
                  icon: Icons.login_rounded),
              _RecordRow(
                  label: 'Time-out',
                  value: record.checkOut ?? 'Not recorded',
                  icon: Icons.logout_rounded),
              Text('Recorded status: ${record.status}',
                  style: AppTextStyles.labelSmall),
            ] else
              _RecordRow(
                  label:
                      '${record.gateType} · ${record.isFlagged ? 'Needs review' : record.status}',
                  value: formatAppDateTime(record.scannedAt,
                      fallback: 'Time unavailable'),
                  icon: record.gateType == 'Time-Out'
                      ? Icons.logout_rounded
                      : Icons.login_rounded),
            if (record.flagNote != null)
              Padding(
                  padding: const EdgeInsets.only(top: 2, bottom: 8),
                  child: Text('Note: ${record.flagNote}',
                      style: AppTextStyles.bodySmall
                          .copyWith(color: AppColors.textSecondary))),
          ],
          if (session.records.isNotEmpty &&
              !session.records.any((record) => record.gateType == 'Summary') &&
              !session.records.any((record) => record.hasTimeIn))
            const _RecordRow(
                label: 'Time-in',
                value: 'Not recorded',
                icon: Icons.login_rounded),
          if (session.requiresTimeOut &&
              !session.records.any((record) => record.gateType == 'Summary') &&
              !session.records.any((record) => record.hasTimeOut))
            const _RecordRow(
                label: 'Required time-out',
                value: 'Not recorded',
                icon: Icons.logout_rounded),
        ]),
      );
}

class _RecordRow extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  const _RecordRow(
      {required this.label, required this.value, required this.icon});
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: AppColors.primary, size: 17),
        const SizedBox(width: 8),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label,
              style: AppTextStyles.bodySmall.copyWith(
                  fontWeight: FontWeight.w600, color: AppColors.primaryDark)),
          const SizedBox(height: 3),
          Text(value, style: AppTextStyles.labelSmall),
        ])),
      ]));
}

class _StatusBadge extends StatelessWidget {
  final StudentAttendanceStatus status;
  const _StatusBadge({required this.status});
  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      StudentAttendanceStatus.complete ||
      StudentAttendanceStatus.present =>
        AppColors.success,
      StudentAttendanceStatus.absent => AppColors.error,
      StudentAttendanceStatus.flagged ||
      StudentAttendanceStatus.incomplete ||
      StudentAttendanceStatus.late =>
        const Color(0xFF966400),
      _ => AppColors.primary,
    };
    return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
            color: color.withValues(alpha: .09),
            borderRadius: BorderRadius.circular(8)),
        child: Text(status.label,
            style: AppTextStyles.bodySmall
                .copyWith(color: color, fontWeight: FontWeight.w700)));
  }
}

class _LifecycleBadge extends StatelessWidget {
  final String label;
  const _LifecycleBadge(this.label);
  @override
  Widget build(BuildContext context) => Text(label,
      style: AppTextStyles.labelSmall.copyWith(color: AppColors.textSecondary));
}

class _Message extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;
  const _Message(
      {required this.icon,
      required this.title,
      required this.message,
      this.action});
  @override
  Widget build(BuildContext context) => Center(
      child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: .07),
                    shape: BoxShape.circle),
                child: Icon(icon, color: AppColors.primary, size: 36)),
            const SizedBox(height: 18),
            Text(title,
                textAlign: TextAlign.center,
                style: AppTextStyles.h2
                    .copyWith(color: AppColors.primaryDark, fontSize: 18)),
            const SizedBox(height: 8),
            Text(message,
                textAlign: TextAlign.center,
                style: AppTextStyles.bodyMedium
                    .copyWith(color: AppColors.textSecondary)),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ])));
}
