
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:image_picker/image_picker.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

final FlutterLocalNotificationsPlugin notificationPlugin =
FlutterLocalNotificationsPlugin();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.initialize();
  runApp(const ScheduleCheckApp());
}

class NotificationService {
  static Future<void> initialize() async {
    tz.initializeTimeZones();

    try {
      final timezoneInfo = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(timezoneInfo.identifier));
    } catch (_) {
      tz.setLocalLocation(tz.getLocation('Asia/Seoul'));
    }

    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initializationSettings = InitializationSettings(android: androidSettings);

    await notificationPlugin.initialize(initializationSettings);

    if (!kIsWeb && Platform.isAndroid) {
      final androidPlugin =
      notificationPlugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

      await androidPlugin?.requestNotificationsPermission();
    }
  }

  static NotificationDetails notificationDetails() {
    const androidDetails = AndroidNotificationDetails(
      'schedule_check_channel',
      '일정첵 알림',
      channelDescription: '일정과 반복 일정 알림을 표시합니다.',
      importance: Importance.max,
      priority: Priority.high,
    );

    return const NotificationDetails(android: androidDetails);
  }

  static Future<void> scheduleOneTimeNotification({
    required int id,
    required String title,
    required String body,
    required DateTime scheduleDateTime,
  }) async {
    if (kIsWeb) return;

    final scheduledTime = tz.TZDateTime.from(scheduleDateTime, tz.local);

    if (scheduledTime.isBefore(tz.TZDateTime.now(tz.local))) {
      return;
    }

    await notificationPlugin.zonedSchedule(
      id,
      title,
      body,
      scheduledTime,
      notificationDetails(),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  static Future<void> scheduleWeeklyNotification({
    required int id,
    required String title,
    required String body,
    required int weekday,
    required TimeOfDay time,
    required int alarmBeforeMinutes,
  }) async {
    if (kIsWeb) return;

    final now = tz.TZDateTime.now(tz.local);

    var scheduledTime = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      time.hour,
      time.minute,
    ).subtract(Duration(minutes: alarmBeforeMinutes));

    int daysUntil = weekday - now.weekday;

    if (daysUntil < 0 || (daysUntil == 0 && scheduledTime.isBefore(now))) {
      daysUntil += 7;
    }

    scheduledTime = scheduledTime.add(Duration(days: daysUntil));

    await notificationPlugin.zonedSchedule(
      id,
      title,
      body,
      scheduledTime,
      notificationDetails(),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
    );
  }

  static Future<void> cancelNotification(int id) async {
    await notificationPlugin.cancel(id);
  }
}

void showAppSnackBar(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message)),
  );
}

Color categoryColor(String category) {
  switch (category) {
    case '약속':
      return Colors.green;
    case '과제':
      return Colors.blue;
    case '수업':
      return Colors.orange;
    case '기본':
    default:
      return Colors.grey;
  }
}

IconData categoryIcon(String category) {
  switch (category) {
    case '약속':
      return Icons.people;
    case '과제':
      return Icons.assignment;
    case '수업':
      return Icons.menu_book;
    case '기본':
    default:
      return Icons.event_note;
  }
}

Widget categoryChip(String category) {
  final color = categoryColor(category);

  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: color.withOpacity(0.15),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: color),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(categoryIcon(category), size: 14, color: color),
        const SizedBox(width: 4),
        Text(
          category,
          style: TextStyle(
            color: color,
            fontWeight: FontWeight.bold,
            fontSize: 12,
          ),
        ),
      ],
    ),
  );
}

class ScheduleCheckApp extends StatelessWidget {
  const ScheduleCheckApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: '일정첵',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

class Schedule {
  int notificationId;
  String title;
  String memo;
  String category;
  DateTime dateTime;
  bool isDone;
  bool alarmEnabled;
  int alarmBeforeMinutes;
  bool inMemoryFilm;
  String? imagePath;

  Schedule({
    required this.notificationId,
    required this.title,
    required this.memo,
    this.category = '기본',
    required this.dateTime,
    this.isDone = false,
    this.alarmEnabled = true,
    this.alarmBeforeMinutes = 60,
    this.inMemoryFilm = false,
    this.imagePath,
  });
}

class TrashSchedule {
  Schedule schedule;
  DateTime deletedAt;

  TrashSchedule({
    required this.schedule,
    required this.deletedAt,
  });
}

class RepeatSchedule {
  int notificationId;
  String title;
  String memo;
  int weekday;
  TimeOfDay time;
  bool enabled;
  bool alarmEnabled;
  int alarmBeforeMinutes;

  RepeatSchedule({
    required this.notificationId,
    required this.title,
    required this.memo,
    required this.weekday,
    required this.time,
    this.enabled = true,
    this.alarmEnabled = true,
    this.alarmBeforeMinutes = 30,
  });
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final List<Schedule> schedules = [];
  final List<Schedule> memoryFilmSchedules = [];
  final List<TrashSchedule> trashedSchedules = [];
  final List<RepeatSchedule> repeatSchedules = [];

  int currentIndex = 0;
  int nextNotificationId = 1;

  int createNotificationId() {
    nextNotificationId++;
    return nextNotificationId;
  }

  void saveToMemoryFilmArchive(Schedule schedule) {
    if (!schedule.inMemoryFilm) return;

    final alreadyExists = memoryFilmSchedules.any(
          (item) => item.notificationId == schedule.notificationId,
    );

    if (alreadyExists) {
      final index = memoryFilmSchedules.indexWhere(
            (item) => item.notificationId == schedule.notificationId,
      );
      memoryFilmSchedules[index] = schedule;
    } else {
      memoryFilmSchedules.add(schedule);
    }
  }

  String formatDateTime(DateTime dateTime) {
    return '${dateTime.year}/${dateTime.month}/${dateTime.day} '
        '${dateTime.hour.toString().padLeft(2, '0')}:'
        '${dateTime.minute.toString().padLeft(2, '0')}';
  }

  String formatTimeOfDay(TimeOfDay time) {
    return '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')}';
  }

  String weekdayText(int weekday) {
    switch (weekday) {
      case 1:
        return '월요일';
      case 2:
        return '화요일';
      case 3:
        return '수요일';
      case 4:
        return '목요일';
      case 5:
        return '금요일';
      case 6:
        return '토요일';
      case 7:
        return '일요일';
      default:
        return '';
    }
  }

  String alarmText({
    required bool alarmEnabled,
    required int alarmBeforeMinutes,
  }) {
    if (!alarmEnabled) return '알림 비활성화';
    if (alarmBeforeMinutes == 0) return '일정 시작 시간 알림';
    return '일정 $alarmBeforeMinutes분 전 알림';
  }

  DateTime getNextRepeatDate(RepeatSchedule schedule) {
    final now = DateTime.now();

    DateTime target = DateTime(
      now.year,
      now.month,
      now.day,
      schedule.time.hour,
      schedule.time.minute,
    );

    int daysUntil = schedule.weekday - now.weekday;

    if (daysUntil < 0 || (daysUntil == 0 && target.isBefore(now))) {
      daysUntil += 7;
    }

    return target.add(Duration(days: daysUntil));
  }

  Future<void> reserveScheduleNotification(Schedule schedule) async {
    await NotificationService.cancelNotification(schedule.notificationId);

    if (!schedule.alarmEnabled) return;

    final notificationTime = schedule.dateTime.subtract(
      Duration(minutes: schedule.alarmBeforeMinutes),
    );

    await NotificationService.scheduleOneTimeNotification(
      id: schedule.notificationId,
      title: '일정첵',
      body: '[${schedule.category}] ${schedule.title} 일정이 곧 시작됩니다.',
      scheduleDateTime: notificationTime,
    );
  }

  Future<void> reserveRepeatScheduleNotification(RepeatSchedule schedule) async {
    await NotificationService.cancelNotification(schedule.notificationId);

    if (!schedule.enabled || !schedule.alarmEnabled) return;

    await NotificationService.scheduleWeeklyNotification(
      id: schedule.notificationId,
      title: '일정첵 반복 일정',
      body: '${schedule.title} 일정이 곧 시작됩니다.',
      weekday: schedule.weekday,
      time: schedule.time,
      alarmBeforeMinutes: schedule.alarmBeforeMinutes,
    );
  }

  Future<void> addSchedule(Schedule schedule) async {
    await reserveScheduleNotification(schedule);
    setState(() {
      schedules.add(schedule);
      saveToMemoryFilmArchive(schedule);
    });
  }

  Future<void> updateSchedule(int index, Schedule schedule) async {
    await reserveScheduleNotification(schedule);
    setState(() {
      schedules[index] = schedule;
      saveToMemoryFilmArchive(schedule);
    });
  }

  Future<void> deleteSchedule(int index) async {
    await NotificationService.cancelNotification(schedules[index].notificationId);
    setState(() {
      final deletedSchedule = schedules.removeAt(index);
      saveToMemoryFilmArchive(deletedSchedule);
      trashedSchedules.add(
        TrashSchedule(
          schedule: deletedSchedule,
          deletedAt: DateTime.now(),
        ),
      );
    });
  }

  Future<void> restoreScheduleFromTrash(int index) async {
    final trashItem = trashedSchedules[index];
    await reserveScheduleNotification(trashItem.schedule);

    setState(() {
      schedules.add(trashItem.schedule);
      schedules.sort((a, b) => a.dateTime.compareTo(b.dateTime));
      trashedSchedules.removeAt(index);
    });
  }

  void permanentlyDeleteTrashSchedule(int index) {
    setState(() {
      trashedSchedules.removeAt(index);
    });
  }

  void emptyTrash() {
    setState(() {
      trashedSchedules.clear();
    });
  }

  void deleteMemoryFilmSchedule(int index) {
    setState(() {
      memoryFilmSchedules.removeAt(index);
    });
  }

  void toggleDone(int index, bool? value) {
    setState(() {
      schedules[index].isDone = value ?? false;
    });
  }

  Future<void> addRepeatSchedule(RepeatSchedule schedule) async {
    await reserveRepeatScheduleNotification(schedule);
    setState(() {
      repeatSchedules.add(schedule);
    });
  }

  Future<void> updateRepeatSchedule(int index, RepeatSchedule schedule) async {
    await reserveRepeatScheduleNotification(schedule);
    setState(() {
      repeatSchedules[index] = schedule;
    });
  }

  Future<void> deleteRepeatSchedule(int index) async {
    await NotificationService.cancelNotification(
      repeatSchedules[index].notificationId,
    );
    setState(() {
      repeatSchedules.removeAt(index);
    });
  }

  Future<void> toggleRepeatSchedule(int index, bool value) async {
    setState(() {
      repeatSchedules[index].enabled = value;
    });

    await reserveRepeatScheduleNotification(repeatSchedules[index]);
  }

  void confirmDeleteSchedule(int index) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('일정 삭제'),
          content: const Text('정말 일정을 삭제하시겠습니까?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('취소'),
            ),
            TextButton(
              onPressed: () async {
                await deleteSchedule(index);
                if (mounted) Navigator.pop(context);
              },
              child: const Text('삭제'),
            ),
          ],
        );
      },
    );
  }

  void confirmDeleteRepeatSchedule(int index) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('반복 일정 삭제'),
          content: const Text('정말 반복 일정을 삭제하시겠습니까?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('취소'),
            ),
            TextButton(
              onPressed: () async {
                await deleteRepeatSchedule(index);
                if (mounted) Navigator.pop(context);
              },
              child: const Text('삭제'),
            ),
          ],
        );
      },
    );
  }

  void showScheduleDetail(Schedule schedule) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text('${schedule.inMemoryFilm ? "🎞️ " : ""}${schedule.title}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('시간: ${formatDateTime(schedule.dateTime)}'),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Text('카테고리: '),
                    categoryChip(schedule.category),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '알림: ${alarmText(
                    alarmEnabled: schedule.alarmEnabled,
                    alarmBeforeMinutes: schedule.alarmBeforeMinutes,
                  )}',
                ),
                const SizedBox(height: 8),
                Text('추억필름: ${schedule.inMemoryFilm ? "저장됨" : "저장 안 함"}'),
                const SizedBox(height: 12),
                const Text(
                  '메모',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(schedule.memo.isEmpty ? '작성된 메모가 없습니다.' : schedule.memo),
                if (schedule.imagePath != null) ...[
                  const SizedBox(height: 16),
                  const Text(
                    '사진',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  ImagePreview(
                    imagePath: schedule.imagePath!,
                    height: 180,
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('닫기'),
            ),
          ],
        );
      },
    );
  }

  void showRepeatScheduleDetail(RepeatSchedule schedule) {
    final nextDate = getNextRepeatDate(schedule);

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(schedule.title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('반복: 매주 ${weekdayText(schedule.weekday)}'),
              const SizedBox(height: 8),
              Text('시간: ${formatTimeOfDay(schedule.time)}'),
              const SizedBox(height: 8),
              Text('다음 일정: ${formatDateTime(nextDate)}'),
              const SizedBox(height: 8),
              Text(
                '알림: ${alarmText(
                  alarmEnabled: schedule.alarmEnabled,
                  alarmBeforeMinutes: schedule.alarmBeforeMinutes,
                )}',
              ),
              const SizedBox(height: 8),
              Text('상태: ${schedule.enabled ? "ON" : "OFF"}'),
              const SizedBox(height: 12),
              const Text(
                '메모',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(schedule.memo.isEmpty ? '작성된 메모가 없습니다.' : schedule.memo),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('닫기'),
            ),
          ],
        );
      },
    );
  }

  Future<void> goToAddSchedulePage() async {
    final result = await Navigator.push<Schedule>(
      context,
      MaterialPageRoute(
        builder: (context) => AddEditSchedulePage(
          notificationId: createNotificationId(),
        ),
      ),
    );

    if (result != null) {
      await addSchedule(result);
      if (mounted) showAppSnackBar(context, '일정이 저장되었습니다.');
    }
  }

  Future<void> goToEditSchedulePage(int index) async {
    final result = await Navigator.push<Schedule>(
      context,
      MaterialPageRoute(
        builder: (context) => AddEditSchedulePage(
          schedule: schedules[index],
          notificationId: schedules[index].notificationId,
        ),
      ),
    );

    if (result != null) {
      await updateSchedule(index, result);
      if (mounted) showAppSnackBar(context, '일정이 수정되었습니다.');
    }
  }

  Future<void> goToAddRepeatSchedulePage() async {
    final result = await Navigator.push<RepeatSchedule>(
      context,
      MaterialPageRoute(
        builder: (context) => AddEditRepeatSchedulePage(
          notificationId: createNotificationId(),
        ),
      ),
    );

    if (result != null) {
      await addRepeatSchedule(result);
      if (mounted) showAppSnackBar(context, '반복 일정이 저장되었습니다.');
    }
  }

  Future<void> goToEditRepeatSchedulePage(int index) async {
    final result = await Navigator.push<RepeatSchedule>(
      context,
      MaterialPageRoute(
        builder: (context) => AddEditRepeatSchedulePage(
          schedule: repeatSchedules[index],
          notificationId: repeatSchedules[index].notificationId,
        ),
      ),
    );

    if (result != null) {
      await updateRepeatSchedule(index, result);
      if (mounted) showAppSnackBar(context, '반복 일정이 수정되었습니다.');
    }
  }

  void onFabPressed() {
    if (currentIndex == 2) {
      goToAddRepeatSchedulePage();
    } else {
      goToAddSchedulePage();
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      ScheduleListPage(
        schedules: schedules,
        formatDateTime: formatDateTime,
        alarmText: alarmText,
        onToggleDone: toggleDone,
        onEdit: goToEditSchedulePage,
        onDelete: confirmDeleteSchedule,
        onDetail: showScheduleDetail,
      ),
      CalendarPage(
        schedules: schedules,
        repeatSchedules: repeatSchedules,
        formatDateTime: formatDateTime,
        formatTimeOfDay: formatTimeOfDay,
        weekdayText: weekdayText,
        alarmText: alarmText,
        onScheduleDetail: showScheduleDetail,
        onRepeatScheduleDetail: showRepeatScheduleDetail,
      ),
      RepeatSchedulePage(
        repeatSchedules: repeatSchedules,
        getNextRepeatDate: getNextRepeatDate,
        formatDateTime: formatDateTime,
        formatTimeOfDay: formatTimeOfDay,
        weekdayText: weekdayText,
        alarmText: alarmText,
        onToggle: toggleRepeatSchedule,
        onEdit: goToEditRepeatSchedulePage,
        onDelete: confirmDeleteRepeatSchedule,
        onDetail: showRepeatScheduleDetail,
      ),
      MemoryFilmPage(
        schedules: memoryFilmSchedules,
        formatDateTime: formatDateTime,
        alarmText: alarmText,
        onDetail: showScheduleDetail,
        onDelete: deleteMemoryFilmSchedule,
      ),
      TrashPage(
        trashedSchedules: trashedSchedules,
        formatDateTime: formatDateTime,
        onRestore: restoreScheduleFromTrash,
        onDeleteForever: permanentlyDeleteTrashSchedule,
        onEmptyTrash: emptyTrash,
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('일정첵'),
        centerTitle: true,
      ),
      body: pages[currentIndex],
      floatingActionButton: currentIndex == 3 || currentIndex == 4
          ? null
          : FloatingActionButton(
        onPressed: onFabPressed,
        child: const Icon(Icons.add),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: currentIndex,
        onDestinationSelected: (index) {
          setState(() {
            currentIndex = index;
          });
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.list),
            label: '일정 목록',
          ),
          NavigationDestination(
            icon: Icon(Icons.calendar_month),
            label: '캘린더',
          ),
          NavigationDestination(
            icon: Icon(Icons.repeat),
            label: '반복 일정',
          ),
          NavigationDestination(
            icon: Icon(Icons.photo_album),
            label: '추억필름',
          ),
          NavigationDestination(
            icon: Icon(Icons.delete_outline),
            label: '쓰레기통',
          ),
        ],
      ),
    );
  }
}

class ScheduleListPage extends StatelessWidget {
  final List<Schedule> schedules;
  final String Function(DateTime) formatDateTime;
  final String Function({
  required bool alarmEnabled,
  required int alarmBeforeMinutes,
  }) alarmText;
  final void Function(int, bool?) onToggleDone;
  final void Function(int) onEdit;
  final void Function(int) onDelete;
  final void Function(Schedule) onDetail;

  const ScheduleListPage({
    super.key,
    required this.schedules,
    required this.formatDateTime,
    required this.alarmText,
    required this.onToggleDone,
    required this.onEdit,
    required this.onDelete,
    required this.onDetail,
  });

  @override
  Widget build(BuildContext context) {
    if (schedules.isEmpty) {
      return const Center(
        child: Text(
          '등록된 일정이 없습니다.\n오른쪽 아래 + 버튼을 눌러 일정을 추가하세요.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 16),
        ),
      );
    }

    final sortedSchedules = [...schedules];
    sortedSchedules.sort((a, b) => a.dateTime.compareTo(b.dateTime));

    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: sortedSchedules.length,
      itemBuilder: (context, sortedIndex) {
        final schedule = sortedSchedules[sortedIndex];
        final originalIndex = schedules.indexOf(schedule);

        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: ListTile(
            onTap: () => onDetail(schedule),
            leading: Checkbox(
              value: schedule.isDone,
              onChanged: (value) => onToggleDone(originalIndex, value),
            ),
            title: Row(
              children: [
                categoryChip(schedule.category),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${schedule.inMemoryFilm ? "🎞️ " : ""}${schedule.title}',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      decoration: schedule.isDone
                          ? TextDecoration.lineThrough
                          : TextDecoration.none,
                    ),
                  ),
                ),
              ],
            ),
            subtitle: Text(
              '${formatDateTime(schedule.dateTime)}\n'
                  '${alarmText(
                alarmEnabled: schedule.alarmEnabled,
                alarmBeforeMinutes: schedule.alarmBeforeMinutes,
              )}\n'
                  '메모: ${schedule.memo.isEmpty ? "없음" : schedule.memo}',
            ),
            isThreeLine: true,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  onPressed: () => onEdit(originalIndex),
                  icon: const Icon(Icons.edit),
                ),
                IconButton(
                  onPressed: () => onDelete(originalIndex),
                  icon: const Icon(Icons.delete),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}


class TrashPage extends StatelessWidget {
  final List<TrashSchedule> trashedSchedules;
  final String Function(DateTime) formatDateTime;
  final Future<void> Function(int) onRestore;
  final void Function(int) onDeleteForever;
  final void Function() onEmptyTrash;

  const TrashPage({
    super.key,
    required this.trashedSchedules,
    required this.formatDateTime,
    required this.onRestore,
    required this.onDeleteForever,
    required this.onEmptyTrash,
  });

  @override
  Widget build(BuildContext context) {
    if (trashedSchedules.isEmpty) {
      return const Center(
        child: Text(
          '쓰레기통이 비어 있습니다.\n삭제한 일정은 이곳에서 다시 복구할 수 있습니다.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 16),
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '삭제된 일정 ${trashedSchedules.length}개',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: onEmptyTrash,
                icon: const Icon(Icons.delete_forever),
                label: const Text('비우기'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: trashedSchedules.length,
            itemBuilder: (context, index) {
              final trashItem = trashedSchedules[index];
              final schedule = trashItem.schedule;

              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: ListTile(
                  leading: schedule.imagePath == null
                      ? const Icon(Icons.delete_outline)
                      : ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: ImagePreview(
                      imagePath: schedule.imagePath!,
                      width: 48,
                      height: 48,
                    ),
                  ),
                  title: Text(
                    '${schedule.inMemoryFilm ? "🎞️ " : ""}${schedule.title}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(
                    '일정 시간: ${formatDateTime(schedule.dateTime)}\n'
                        '삭제 시간: ${formatDateTime(trashItem.deletedAt)}',
                  ),
                  isThreeLine: true,
                  trailing: Wrap(
                    children: [
                      IconButton(
                        onPressed: () => onRestore(index),
                        icon: const Icon(Icons.restore),
                        tooltip: '복구',
                      ),
                      IconButton(
                        onPressed: () => onDeleteForever(index),
                        icon: const Icon(Icons.delete_forever),
                        tooltip: '완전 삭제',
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class MemoryFilmPage extends StatelessWidget {
  final List<Schedule> schedules;
  final String Function(DateTime) formatDateTime;
  final String Function({
  required bool alarmEnabled,
  required int alarmBeforeMinutes,
  }) alarmText;
  final void Function(Schedule) onDetail;
  final void Function(int) onDelete;

  const MemoryFilmPage({
    super.key,
    required this.schedules,
    required this.formatDateTime,
    required this.alarmText,
    required this.onDetail,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final memorySchedules = schedules
        .where((schedule) => schedule.inMemoryFilm)
        .toList()
      ..sort((a, b) => a.dateTime.compareTo(b.dateTime));

    if (memorySchedules.isEmpty) {
      return const Center(
        child: Text(
          '추억필름에 저장된 일정이 없습니다.\n일정 추가/수정 화면에서 추억필름에 넣기를 켜보세요.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 16),
        ),
      );
    }

    return GridView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: memorySchedules.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        childAspectRatio: 0.78,
      ),
      itemBuilder: (context, index) {
        final schedule = memorySchedules[index];

        return InkWell(
          onTap: () => onDetail(schedule),
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: schedule.imagePath == null
                      ? Container(
                    width: double.infinity,
                    alignment: Alignment.center,
                    color: Colors.black12,
                    child: const Icon(Icons.photo_album, size: 48),
                  )
                      : ImagePreview(
                    imagePath: schedule.imagePath!,
                    width: double.infinity,
                    height: double.infinity,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
                  child: categoryChip(schedule.category),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          schedule.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      IconButton(
                        onPressed: () => onDelete(index),
                        icon: const Icon(Icons.delete_outline, size: 20),
                        tooltip: '추억필름에서 삭제',
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 10, right: 10, bottom: 10),
                  child: Text(
                    formatDateTime(schedule.dateTime),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class CalendarPage extends StatefulWidget {
  final List<Schedule> schedules;
  final List<RepeatSchedule> repeatSchedules;
  final String Function(DateTime) formatDateTime;
  final String Function(TimeOfDay) formatTimeOfDay;
  final String Function(int) weekdayText;
  final String Function({
  required bool alarmEnabled,
  required int alarmBeforeMinutes,
  }) alarmText;
  final void Function(Schedule) onScheduleDetail;
  final void Function(RepeatSchedule) onRepeatScheduleDetail;

  const CalendarPage({
    super.key,
    required this.schedules,
    required this.repeatSchedules,
    required this.formatDateTime,
    required this.formatTimeOfDay,
    required this.weekdayText,
    required this.alarmText,
    required this.onScheduleDetail,
    required this.onRepeatScheduleDetail,
  });

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  DateTime selectedDate = DateTime.now();

  bool isSameDate(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  bool hasMemoryFilm(DateTime date) {
    return widget.schedules.any(
          (schedule) => isSameDate(schedule.dateTime, date) && schedule.inMemoryFilm,
    );
  }

  @override
  Widget build(BuildContext context) {
    final selectedSchedules = widget.schedules.where((schedule) {
      return isSameDate(schedule.dateTime, selectedDate);
    }).toList();

    final selectedRepeatSchedules = widget.repeatSchedules.where((schedule) {
      return schedule.enabled && schedule.weekday == selectedDate.weekday;
    }).toList();

    final memoryDay = hasMemoryFilm(selectedDate);

    return Column(
      children: [
        CalendarDatePicker(
          initialDate: selectedDate,
          firstDate: DateTime(2024),
          lastDate: DateTime(2030),
          onDateChanged: (date) {
            setState(() {
              selectedDate = date;
            });
          },
        ),
        const Divider(),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              '${selectedDate.year}/${selectedDate.month}/${selectedDate.day} 일정'
                  '${memoryDay ? " 🎞️" : ""}',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
        Expanded(
          child: selectedSchedules.isEmpty && selectedRepeatSchedules.isEmpty
              ? const Center(
            child: Text('선택한 날짜에 등록된 일정이 없습니다.'),
          )
              : ListView(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              if (selectedSchedules.isNotEmpty) ...[
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text(
                    '일반 일정',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                ...selectedSchedules.map((schedule) {
                  return Card(
                    child: ListTile(
                      onTap: () => widget.onScheduleDetail(schedule),
                      leading: schedule.imagePath == null
                          ? Icon(
                        schedule.inMemoryFilm
                            ? Icons.photo_album
                            : Icons.event_note,
                      )
                          : ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: ImagePreview(
                          imagePath: schedule.imagePath!,
                          width: 48,
                          height: 48,
                        ),
                      ),
                      title: Row(
                        children: [
                          categoryChip(schedule.category),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${schedule.inMemoryFilm ? "🎞️ " : ""}${schedule.title}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      subtitle: Text(
                        '${widget.formatDateTime(schedule.dateTime)}\n'
                            '${widget.alarmText(
                          alarmEnabled: schedule.alarmEnabled,
                          alarmBeforeMinutes: schedule.alarmBeforeMinutes,
                        )}',
                      ),
                      isThreeLine: true,
                      trailing: const Icon(Icons.chevron_right),
                    ),
                  );
                }),
              ],
              if (selectedRepeatSchedules.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text(
                    '반복 일정',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                ...selectedRepeatSchedules.map((schedule) {
                  return Card(
                    child: ListTile(
                      onTap: () => widget.onRepeatScheduleDetail(schedule),
                      leading: const Icon(Icons.repeat),
                      title: Text(schedule.title),
                      subtitle: Text(
                        '매주 ${widget.weekdayText(schedule.weekday)} '
                            '${widget.formatTimeOfDay(schedule.time)}\n'
                            '${widget.alarmText(
                          alarmEnabled: schedule.alarmEnabled,
                          alarmBeforeMinutes: schedule.alarmBeforeMinutes,
                        )}',
                      ),
                      isThreeLine: true,
                      trailing: const Icon(Icons.chevron_right),
                    ),
                  );
                }),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class RepeatSchedulePage extends StatelessWidget {
  final List<RepeatSchedule> repeatSchedules;
  final DateTime Function(RepeatSchedule) getNextRepeatDate;
  final String Function(DateTime) formatDateTime;
  final String Function(TimeOfDay) formatTimeOfDay;
  final String Function(int) weekdayText;
  final String Function({
  required bool alarmEnabled,
  required int alarmBeforeMinutes,
  }) alarmText;
  final Future<void> Function(int, bool) onToggle;
  final void Function(int) onEdit;
  final void Function(int) onDelete;
  final void Function(RepeatSchedule) onDetail;

  const RepeatSchedulePage({
    super.key,
    required this.repeatSchedules,
    required this.getNextRepeatDate,
    required this.formatDateTime,
    required this.formatTimeOfDay,
    required this.weekdayText,
    required this.alarmText,
    required this.onToggle,
    required this.onEdit,
    required this.onDelete,
    required this.onDetail,
  });

  @override
  Widget build(BuildContext context) {
    if (repeatSchedules.isEmpty) {
      return const Center(
        child: Text(
          '등록된 반복 일정이 없습니다.\n+ 버튼을 눌러 반복 일정을 추가하세요.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 16),
        ),
      );
    }

    final sortedRepeatSchedules = [...repeatSchedules];
    sortedRepeatSchedules.sort((a, b) {
      if (a.enabled != b.enabled) {
        return a.enabled ? -1 : 1;
      }
      return getNextRepeatDate(a).compareTo(getNextRepeatDate(b));
    });

    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: sortedRepeatSchedules.length,
      itemBuilder: (context, sortedIndex) {
        final schedule = sortedRepeatSchedules[sortedIndex];
        final originalIndex = repeatSchedules.indexOf(schedule);
        final nextDate = getNextRepeatDate(schedule);

        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: ListTile(
            onTap: () => onDetail(schedule),
            leading: Switch(
              value: schedule.enabled,
              onChanged: (value) => onToggle(originalIndex, value),
            ),
            title: Text(
              schedule.title,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: schedule.enabled ? null : Colors.grey,
              ),
            ),
            subtitle: Text(
              '매주 ${weekdayText(schedule.weekday)} '
                  '${formatTimeOfDay(schedule.time)}\n'
                  '다음 일정: ${formatDateTime(nextDate)}\n'
                  '${alarmText(
                alarmEnabled: schedule.alarmEnabled,
                alarmBeforeMinutes: schedule.alarmBeforeMinutes,
              )}',
            ),
            isThreeLine: true,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  onPressed: () => onEdit(originalIndex),
                  icon: const Icon(Icons.edit),
                ),
                IconButton(
                  onPressed: () => onDelete(originalIndex),
                  icon: const Icon(Icons.delete),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class AddEditSchedulePage extends StatefulWidget {
  final Schedule? schedule;
  final int notificationId;

  const AddEditSchedulePage({
    super.key,
    this.schedule,
    required this.notificationId,
  });

  @override
  State<AddEditSchedulePage> createState() => _AddEditSchedulePageState();
}

class _AddEditSchedulePageState extends State<AddEditSchedulePage> {
  final TextEditingController titleController = TextEditingController();
  final TextEditingController memoController = TextEditingController();
  final ImagePicker picker = ImagePicker();

  DateTime selectedDate = DateTime.now();
  TimeOfDay selectedTime = TimeOfDay.now();
  String selectedCategory = '기본';
  bool alarmEnabled = true;
  int alarmBeforeMinutes = 60;
  bool inMemoryFilm = false;
  String? imagePath;

  bool get isEditMode => widget.schedule != null;

  @override
  void initState() {
    super.initState();

    if (isEditMode) {
      titleController.text = widget.schedule!.title;
      memoController.text = widget.schedule!.memo;
      selectedCategory = widget.schedule!.category;
      selectedDate = widget.schedule!.dateTime;
      selectedTime = TimeOfDay(
        hour: widget.schedule!.dateTime.hour,
        minute: widget.schedule!.dateTime.minute,
      );
      alarmEnabled = widget.schedule!.alarmEnabled;
      alarmBeforeMinutes = widget.schedule!.alarmBeforeMinutes;
      inMemoryFilm = widget.schedule!.inMemoryFilm;
      imagePath = widget.schedule!.imagePath;
    }
  }

  @override
  void dispose() {
    titleController.dispose();
    memoController.dispose();
    super.dispose();
  }

  Future<void> pickDate() async {
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: selectedDate,
      firstDate: DateTime(2024),
      lastDate: DateTime(2030),
    );

    if (pickedDate != null) {
      setState(() {
        selectedDate = pickedDate;
      });
    }
  }

  Future<void> pickTime() async {
    final pickedTime = await showTimePicker(
      context: context,
      initialTime: selectedTime,
    );

    if (pickedTime != null) {
      setState(() {
        selectedTime = pickedTime;
      });
    }
  }

  Future<void> pickImage() async {
    final pickedImage = await picker.pickImage(
      source: ImageSource.gallery,
    );

    if (pickedImage != null) {
      setState(() {
        imagePath = pickedImage.path;
      });
    }
  }

  void removeImage() {
    setState(() {
      imagePath = null;
    });
  }

  void saveSchedule() {
    if (titleController.text.trim().isEmpty) {
      showAppSnackBar(context, '일정 제목을 입력해주세요.');
      return;
    }

    final dateTime = DateTime(
      selectedDate.year,
      selectedDate.month,
      selectedDate.day,
      selectedTime.hour,
      selectedTime.minute,
    );

    final schedule = Schedule(
      notificationId: widget.notificationId,
      title: titleController.text.trim(),
      memo: memoController.text.trim(),
      category: selectedCategory,
      dateTime: dateTime,
      alarmEnabled: alarmEnabled,
      alarmBeforeMinutes: alarmBeforeMinutes,
      inMemoryFilm: inMemoryFilm,
      imagePath: imagePath,
      isDone: widget.schedule?.isDone ?? false,
    );

    Navigator.pop(context, schedule);
  }

  String formatDate() {
    return '${selectedDate.year}/${selectedDate.month}/${selectedDate.day}';
  }

  String formatTime() {
    return '${selectedTime.hour.toString().padLeft(2, '0')}:'
        '${selectedTime.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(isEditMode ? '일정 수정' : '일정 추가'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            TextField(
              controller: titleController,
              decoration: const InputDecoration(
                labelText: '일정 제목',
                hintText: '예: 과제 제출, 약속, 수업 준비',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: memoController,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: '상세 메모',
                hintText: '일정에 대한 자세한 내용을 입력하세요.',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              value: selectedCategory,
              decoration: const InputDecoration(
                labelText: '카테고리',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: '기본', child: Text('기본')),
                DropdownMenuItem(value: '약속', child: Text('약속')),
                DropdownMenuItem(value: '과제', child: Text('과제')),
                DropdownMenuItem(value: '수업', child: Text('수업')),
              ],
              onChanged: (value) {
                setState(() {
                  selectedCategory = value ?? '기본';
                });
              },
            ),
            const SizedBox(height: 16),
            Card(
              child: Column(
                children: [
                  ListTile(
                    title: const Text('날짜 선택'),
                    subtitle: Text(formatDate()),
                    trailing: const Icon(Icons.calendar_month),
                    onTap: pickDate,
                  ),
                  ListTile(
                    title: const Text('시간 선택'),
                    subtitle: Text(formatTime()),
                    trailing: const Icon(Icons.access_time),
                    onTap: pickTime,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    title: const Text('추억필름에 넣기'),
                    subtitle: const Text('추억필름 탭에서 따로 모아볼 수 있습니다.'),
                    value: inMemoryFilm,
                    onChanged: (value) {
                      setState(() {
                        inMemoryFilm = value;
                      });
                    },
                  ),
                  ListTile(
                    title: const Text('사진 추가'),
                    subtitle: Text(
                      imagePath == null ? '선택된 사진 없음' : '사진이 선택되었습니다.',
                    ),
                    trailing: const Icon(Icons.photo),
                    onTap: pickImage,
                  ),
                  if (imagePath != null) ...[
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: ImagePreview(
                          imagePath: imagePath!,
                          height: 180,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: removeImage,
                      icon: const Icon(Icons.delete),
                      label: const Text('사진 삭제'),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            AlarmSettingCard(
              alarmEnabled: alarmEnabled,
              alarmBeforeMinutes: alarmBeforeMinutes,
              onAlarmEnabledChanged: (value) {
                setState(() {
                  alarmEnabled = value;
                });
              },
              onAlarmBeforeMinutesChanged: (value) {
                setState(() {
                  alarmBeforeMinutes = value ?? 60;
                });
              },
            ),
            const SizedBox(height: 30),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: saveSchedule,
                child: Text(isEditMode ? '수정 완료' : '일정 추가'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AddEditRepeatSchedulePage extends StatefulWidget {
  final RepeatSchedule? schedule;
  final int notificationId;

  const AddEditRepeatSchedulePage({
    super.key,
    this.schedule,
    required this.notificationId,
  });

  @override
  State<AddEditRepeatSchedulePage> createState() =>
      _AddEditRepeatSchedulePageState();
}

class _AddEditRepeatSchedulePageState extends State<AddEditRepeatSchedulePage> {
  final TextEditingController titleController = TextEditingController();
  final TextEditingController memoController = TextEditingController();

  int selectedWeekday = DateTime.now().weekday;
  TimeOfDay selectedTime = TimeOfDay.now();
  bool enabled = true;
  bool alarmEnabled = true;
  int alarmBeforeMinutes = 30;

  bool get isEditMode => widget.schedule != null;

  @override
  void initState() {
    super.initState();

    if (isEditMode) {
      titleController.text = widget.schedule!.title;
      memoController.text = widget.schedule!.memo;
      selectedWeekday = widget.schedule!.weekday;
      selectedTime = widget.schedule!.time;
      enabled = widget.schedule!.enabled;
      alarmEnabled = widget.schedule!.alarmEnabled;
      alarmBeforeMinutes = widget.schedule!.alarmBeforeMinutes;
    }
  }

  @override
  void dispose() {
    titleController.dispose();
    memoController.dispose();
    super.dispose();
  }

  String weekdayText(int weekday) {
    switch (weekday) {
      case 1:
        return '월요일';
      case 2:
        return '화요일';
      case 3:
        return '수요일';
      case 4:
        return '목요일';
      case 5:
        return '금요일';
      case 6:
        return '토요일';
      case 7:
        return '일요일';
      default:
        return '';
    }
  }

  String formatTime() {
    return '${selectedTime.hour.toString().padLeft(2, '0')}:'
        '${selectedTime.minute.toString().padLeft(2, '0')}';
  }

  Future<void> pickTime() async {
    final pickedTime = await showTimePicker(
      context: context,
      initialTime: selectedTime,
    );

    if (pickedTime != null) {
      setState(() {
        selectedTime = pickedTime;
      });
    }
  }

  void saveRepeatSchedule() {
    if (titleController.text.trim().isEmpty) {
      showAppSnackBar(context, '반복 일정 제목을 입력해주세요.');
      return;
    }

    final schedule = RepeatSchedule(
      notificationId: widget.notificationId,
      title: titleController.text.trim(),
      memo: memoController.text.trim(),
      weekday: selectedWeekday,
      time: selectedTime,
      enabled: enabled,
      alarmEnabled: alarmEnabled,
      alarmBeforeMinutes: alarmBeforeMinutes,
    );

    Navigator.pop(context, schedule);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(isEditMode ? '반복 일정 수정' : '반복 일정 추가'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            TextField(
              controller: titleController,
              decoration: const InputDecoration(
                labelText: '반복 일정 제목',
                hintText: '예: 매주 수업 준비, 매주 운동',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: memoController,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: '상세 메모',
                hintText: '반복 일정에 대한 메모를 입력하세요.',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    title: const Text('반복 일정 사용'),
                    subtitle: Text(enabled ? 'ON' : 'OFF'),
                    value: enabled,
                    onChanged: (value) {
                      setState(() {
                        enabled = value;
                      });
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: DropdownButtonFormField<int>(
                      value: selectedWeekday,
                      decoration: const InputDecoration(
                        labelText: '반복 요일',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(value: 1, child: Text('월요일')),
                        DropdownMenuItem(value: 2, child: Text('화요일')),
                        DropdownMenuItem(value: 3, child: Text('수요일')),
                        DropdownMenuItem(value: 4, child: Text('목요일')),
                        DropdownMenuItem(value: 5, child: Text('금요일')),
                        DropdownMenuItem(value: 6, child: Text('토요일')),
                        DropdownMenuItem(value: 7, child: Text('일요일')),
                      ],
                      onChanged: (value) {
                        setState(() {
                          selectedWeekday = value ?? DateTime.now().weekday;
                        });
                      },
                    ),
                  ),
                  ListTile(
                    title: const Text('반복 시간'),
                    subtitle: Text(formatTime()),
                    trailing: const Icon(Icons.access_time),
                    onTap: pickTime,
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      '매주 ${weekdayText(selectedWeekday)} ${formatTime()} 반복',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            AlarmSettingCard(
              alarmEnabled: alarmEnabled,
              alarmBeforeMinutes: alarmBeforeMinutes,
              onAlarmEnabledChanged: (value) {
                setState(() {
                  alarmEnabled = value;
                });
              },
              onAlarmBeforeMinutesChanged: (value) {
                setState(() {
                  alarmBeforeMinutes = value ?? 30;
                });
              },
            ),
            const SizedBox(height: 30),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: saveRepeatSchedule,
                child: Text(isEditMode ? '수정 완료' : '반복 일정 추가'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AlarmSettingCard extends StatelessWidget {
  final bool alarmEnabled;
  final int alarmBeforeMinutes;
  final void Function(bool) onAlarmEnabledChanged;
  final void Function(int?) onAlarmBeforeMinutesChanged;

  const AlarmSettingCard({
    super.key,
    required this.alarmEnabled,
    required this.alarmBeforeMinutes,
    required this.onAlarmEnabledChanged,
    required this.onAlarmBeforeMinutesChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Column(
        children: [
          SwitchListTile(
            title: const Text('알림 설정'),
            subtitle: Text(alarmEnabled ? '알림 사용 중' : '알림 꺼짐'),
            value: alarmEnabled,
            onChanged: onAlarmEnabledChanged,
          ),
          if (alarmEnabled)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: DropdownButtonFormField<int>(
                value: alarmBeforeMinutes,
                decoration: const InputDecoration(
                  labelText: '알림 시간',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(
                    value: 0,
                    child: Text('일정 시작 시간'),
                  ),
                  DropdownMenuItem(
                    value: 10,
                    child: Text('10분 전'),
                  ),
                  DropdownMenuItem(
                    value: 30,
                    child: Text('30분 전'),
                  ),
                  DropdownMenuItem(
                    value: 60,
                    child: Text('1시간 전'),
                  ),
                  DropdownMenuItem(
                    value: 120,
                    child: Text('2시간 전'),
                  ),
                ],
                onChanged: onAlarmBeforeMinutesChanged,
              ),
            ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

class ImagePreview extends StatelessWidget {
  final String imagePath;
  final double? width;
  final double height;

  const ImagePreview({
    super.key,
    required this.imagePath,
    this.width,
    required this.height,
  });

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) {
      return Container(
        width: width ?? double.infinity,
        height: height,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          color: Colors.black12,
        ),
        child: const Text(
          '웹 실행에서는 사진 미리보기가 제한됩니다.',
          textAlign: TextAlign.center,
        ),
      );
    }

    return Image.file(
      File(imagePath),
      width: width ?? double.infinity,
      height: height,
      fit: BoxFit.cover,
    );
  }
}
