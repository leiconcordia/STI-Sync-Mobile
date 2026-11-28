import 'package:sti_sync/features/auth/models/student_model.dart';
import 'package:sti_sync/features/events/models/event_model.dart';

StudentModel historyStudent() => StudentModel(
      id: 'student-doc',
      authUid: 'student-auth',
      studentId: '02000123456',
      firstName: 'Test',
      lastName: 'Student',
      middleName: '',
      dateOfBirth: '2004-01-01',
      sex: 'Female',
      contactNumber: '9171234567',
      courseId: 'bsit',
      courseName: 'Information Technology',
      courseCode: 'BSIT',
      departmentId: 'ict',
      departmentName: 'ICT',
      yearLevel: '1st Year',
      section: 'A',
      schoolYear: '2026-2027',
      semester: '1st Semester',
      academicLevel: 'COLLEGE',
      email: 'student@test.example',
      profilePhotoUrl: '',
      schoolIdPhotoUrl: '',
      status: 'ACTIVE',
      registrationSource: 'MANUAL',
      addedBy: 'admin',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

Map<String, dynamic> historyEventMap(
        {String title = 'College Week',
        Map<String, dynamic> extra = const {}}) =>
    {
      'title': title,
      'isPublished': true,
      'isVisible': true,
      'status': 'approved',
      'proposalStatus': 'approved',
      'allStudents': true,
      'attendanceEnabled': true,
      'enableQRTickets': true,
      'schoolYear': '2026-2027',
      'semester': '1st Semester',
      'date': '2026-11-12',
      'startTime': '09:00',
      'endTime': '11:00',
      'venueName': 'STI Gymnasium',
      'createdAt': DateTime(2026).toIso8601String(),
      'sessions': [historySession()],
      ...extra,
    };

Map<String, dynamic> historySession(
        {String id = 'morning',
        String date = '2026-11-12',
        bool timeOut = true}) =>
    {
      'id': id,
      'title': 'Morning session',
      'date': date,
      'startTime': '09:00',
      'endTime': '11:00',
      'timeInOpen': '08:00',
      'timeInClose': '09:30',
      'hasTimeOut': timeOut,
      'timeOutOpen': '10:30',
      'timeOutClose': '11:30',
    };

EventModel historyEvent(
        {String id = 'event', Map<String, dynamic> extra = const {}}) =>
    EventModel.fromMap(id, historyEventMap(extra: extra));
