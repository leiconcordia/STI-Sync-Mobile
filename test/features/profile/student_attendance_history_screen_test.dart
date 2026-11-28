import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:sti_sync/core/theme/app_theme.dart';
import 'package:sti_sync/features/profile/models/student_activity_attendance.dart';
import 'package:sti_sync/features/profile/models/student_attendance_record.dart';
import 'package:sti_sync/features/profile/repositories/student_attendance_repository.dart';
import 'package:sti_sync/features/profile/viewmodels/student_attendance_history_viewmodel.dart';
import 'package:sti_sync/features/profile/views/student_attendance_history_screen.dart';
import 'package:sti_sync/shared/providers/providers.dart';
import 'attendance_fixtures.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    // Supply the SDK test font as an asset so tests never depend on a font CDN.
    // Production still uses the app's existing Inter styles unchanged.
    final config =
        jsonDecode(File('.dart_tool/package_config.json').readAsStringSync())
            as Map<String, dynamic>;
    final packages = config['packages'] as List<dynamic>;
    final flutter = packages
        .cast<Map<String, dynamic>>()
        .firstWhere((package) => package['name'] == 'flutter');
    final root = Uri.parse('${flutter['rootUri']}/');
    final bytes = File.fromUri(root.resolve(
            '../../bin/cache/artifacts/material_fonts/roboto-regular.ttf'))
        .readAsBytesSync();
    final icons = File.fromUri(root.resolve(
            '../../bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'))
        .readAsBytesSync();
    await (FontLoader('MaterialIcons')
          ..addFont(Future.value(ByteData.sublistView(icons))))
        .load();
    final manifest = <String, Object>{
      for (final weight in [
        'Regular',
        'Medium',
        'SemiBold',
        'Bold',
        'ExtraBold'
      ])
        'test/fonts/Inter-$weight.ttf': [
          {'asset': 'test/fonts/Inter-$weight.ttf'}
        ],
    };
    binding.defaultBinaryMessenger.setMockMessageHandler('flutter/assets',
        (message) async {
      final name = utf8.decode(message!.buffer.asUint8List());
      if (name == 'AssetManifest.bin') {
        return const StandardMessageCodec().encodeMessage(manifest);
      }
      if (name.startsWith('test/fonts/')) return ByteData.sublistView(bytes);
      return null;
    });
  });

  final records = [
    StudentAttendanceRecord(
        id: 'in',
        eventId: 'event',
        sessionId: 'morning',
        gateType: 'Time-In',
        status: 'Present',
        scannedAt: DateTime(2026, 11, 12, 9)),
    StudentAttendanceRecord(
        id: 'out',
        eventId: 'event',
        sessionId: 'morning',
        gateType: 'Time-Out',
        status: 'Present',
        scannedAt: DateTime(2026, 11, 12, 11)),
  ];
  final history = StudentAttendanceHistoryViewModel.buildHistory(
      StudentAttendanceData(
        events: [
          historyEvent(),
          historyEvent(id: 'future', extra: {
            'title': 'Leadership Workshop',
            'date': '2026-11-13',
            'sessions': [historySession(date: '2026-11-13')]
          })
        ],
        records: records,
        assignedEventIds: const {},
      ),
      historyStudent(),
      [],
      DateTime(2026, 11, 12, 12));

  Widget app(Stream<List<StudentActivityAttendance>> stream,
          {double textScale = 1}) =>
      ProviderScope(
        overrides: [
          myAttendanceHistoryStreamProvider.overrideWith((ref) => stream),
          attendanceHistoryViewModelProvider.overrideWith((ref) =>
              StudentAttendanceHistoryViewModel(
                  StudentAttendanceRepository(FakeFirebaseFirestore()))),
        ],
        child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: RepaintBoundary(
                key: const Key('history-preview'),
                child: MediaQuery(
                    data: MediaQueryData(
                        size: const Size(390, 844),
                        textScaler: TextScaler.linear(textScale)),
                    child: const StudentAttendanceHistoryScreen()))),
      );

  testWidgets(
      'shows participant activities without scans and expands actual time-in/out records',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(app(Stream.value(history)));
    await tester.pumpAndSettle();
    expect(find.text('Leadership Workshop'), findsOneWidget);
    expect(find.text('College Week'), findsOneWidget);
    expect(find.text('Upcoming'), findsOneWidget);
    expect(find.text('Complete'), findsOneWidget);
    await tester.runAsync(() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const Key('history-preview')));
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('build/attendance-history-preview.png')
          .writeAsBytesSync(bytes!.buffer.asUint8List());
      image.dispose();
    });
    await tester.ensureVisible(find.text('College Week'));
    await tester.tap(find.text('College Week'));
    await tester.pumpAndSettle();
    expect(find.text('Time-In · Present'), findsOneWidget);
    expect(find.text('Time-Out · Present'), findsOneWidget);
    expect(find.textContaining('9:00 AM'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('filters activities and fits a narrow screen with large text',
      (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(app(Stream.value(history), textScale: 1.4));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('No records').last);
    await tester.tap(find.text('No records').last);
    await tester.pumpAndSettle();
    expect(find.text('Leadership Workshop'), findsOneWidget);
    expect(find.text('College Week'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty and failed history have clear states with retry',
      (tester) async {
    await tester.pumpWidget(app(Stream.value([])));
    await tester.pumpAndSettle();
    expect(find.text('No participant activities yet'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(Stream.error(StateError('test failure'))));
    await tester.pumpAndSettle();
    expect(find.text('Couldn’t load your attendance'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
