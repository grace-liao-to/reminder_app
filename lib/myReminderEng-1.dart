import 'dart:async';

import 'package:material_ui/material_ui.dart';

void main() {
  runApp(const MyApp());
}

enum RepeatType { none, weekly, monthly, yearly }

class Reminder {
  final String id;
  final String title;
  final DateTime scheduledTime;
  final RepeatType repeatType;

  Reminder({
    required this.id,
    required this.title,
    required this.scheduledTime,
    this.repeatType = RepeatType.none,
  });

  DateTime? nextOccurrence(DateTime now) {
    if (repeatType == RepeatType.none) {
      return scheduledTime.isAfter(now) ? scheduledTime : null;
    }

    var candidate = scheduledTime;
    switch (repeatType) {
      case RepeatType.none:
        return null;
      case RepeatType.weekly:
        while (!candidate.isAfter(now)) {
          candidate = candidate.add(const Duration(days: 7));
        }
        return candidate;
      case RepeatType.monthly:
        var monthOffset = 0;
        while (!candidate.isAfter(now)) {
          monthOffset++;
          candidate = _addMonthsClamped(scheduledTime, monthOffset);
        }
        return candidate;
      case RepeatType.yearly:
        var yearOffset = 1;
        while (!candidate.isAfter(now)) {
          candidate = _addMonthsClamped(scheduledTime, yearOffset * 12);
          yearOffset++;
        }
        return candidate;
    }
  }

  static DateTime _addMonthsClamped(DateTime base, int monthsToAdd) {
    final totalMonths = base.year * 12 + (base.month - 1) + monthsToAdd;
    final targetYear = totalMonths ~/ 12;
    final targetMonth = (totalMonths % 12) + 1;
    final lastDay = DateTime(targetYear, targetMonth + 1, 0).day;
    final clampedDay = base.day > lastDay ? lastDay : base.day;
    return DateTime(
      targetYear,
      targetMonth,
      clampedDay,
      base.hour,
      base.minute,
    );
  }
}

class RingingController {
  final int maxRings = 3;
  final int ringDurationSeconds = 2;
  final int intervalSeconds = 1;
  Timer? _timer;

  void startRinging(String reminderTitle, Function(String) updateUI) {
    int ringCount = 1;
    updateUI(
      '🔔 Ringing started for: $reminderTitle\nPlaying ring 1 of $maxRings...',
    );

    final totalCycle = Duration(seconds: ringDurationSeconds + intervalSeconds);

    _timer = Timer.periodic(totalCycle, (timer) {
      ringCount++;
      if (ringCount <= maxRings) {
        updateUI('🔔 Playing ring $ringCount of $maxRings for: $reminderTitle');
      } else {
        timer.cancel();
        updateUI('⏹ All $maxRings rings finished for: $reminderTitle');
      }
    });
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(home: ReminderHomePage());
  }
}

class ReminderHomePage extends StatefulWidget {
  const ReminderHomePage({super.key});

  @override
  _ReminderHomePageState createState() => _ReminderHomePageState();
}

class _ReminderHomePageState extends State<ReminderHomePage> {
  final List<Reminder> _reminders = [];
  final RingingController _controller = RingingController();
  String _statusMessage = 'Customize your reminders.';

  @override
  void initState() {
    super.initState();
    _loadSampleReminders();
  }

  void _loadSampleReminders() {
    setState(() {
      _reminders.addAll([
        Reminder(
          id: '1',
          title: 'Morning Meeting',
          scheduledTime: DateTime.now().subtract(const Duration(hours: 2)),
          repeatType: RepeatType.weekly,
        ),
        Reminder(
          id: '2',
          title: 'Water Break',
          scheduledTime: DateTime.now().subtract(const Duration(minutes: 5)),
          repeatType: RepeatType.none,
        ),
      ]);
    });
  }

  void _showAddReminderDialog() {
    final titleController = TextEditingController();
    RepeatType selectedRepeat = RepeatType.none;
    TimeOfDay selectedTime = TimeOfDay.now();

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('New Reminder'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: titleController,
                      decoration: const InputDecoration(labelText: 'Title'),
                    ),
                    const SizedBox(height: 15),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Time:'),
                        TextButton(
                          onPressed: () async {
                            final TimeOfDay? picked = await showTimePicker(
                              context: context,
                              initialTime: selectedTime,
                            );
                            if (picked != null && picked != selectedTime) {
                              setDialogState(() {
                                selectedTime = picked;
                              });
                            }
                          },
                          child: Text(
                            selectedTime.format(context),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    DropdownButton<RepeatType>(
                      value: selectedRepeat,
                      isExpanded: true,
                      onChanged: (val) {
                        if (val != null) {
                          setDialogState(() => selectedRepeat = val);
                        }
                      },
                      items: RepeatType.values.map((type) {
                        return DropdownMenuItem(
                          value: type,
                          child: Text(type.name.toUpperCase()),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () {
                    if (titleController.text.trim().isEmpty) return;

                    final now = DateTime.now();
                    final newReminder = Reminder(
                      id: DateTime.now().millisecondsSinceEpoch.toString(),
                      title: titleController.text.trim(),
                      scheduledTime: DateTime(
                        now.year,
                        now.month,
                        now.day,
                        selectedTime.hour,
                        selectedTime.minute,
                      ),
                      repeatType: selectedRepeat,
                    );

                    setState(() {
                      _reminders.add(newReminder);
                      _statusMessage = 'Added: ${newReminder.title}';
                    });

                    Navigator.pop(context);
                  },
                  child: const Text('Add'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _testRing(Reminder reminder) {
    setState(() {
      _statusMessage = 'Testing ring for: ${reminder.title}';
    });
    _controller.startRinging(reminder.title, (status) {
      setState(() {
        _statusMessage = status;
      });
    });
  }

  @override
  void dispose() {
    _controller.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('My Reminder App')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: Text(
              _statusMessage,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: _reminders.length,
              itemBuilder: (context, index) {
                final item = _reminders[index];
                final nextTime = item.nextOccurrence(DateTime.now());
                return ListTile(
                  title: Text(item.title),
                  subtitle: Text(
                    'Repeat: ${item.repeatType.name.toUpperCase()} | Next: ${nextTime != null ? nextTime.toString().substring(0, 16) : "Expired"}',
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.notifications_active),
                    onPressed: () => _testRing(item),
                  ),
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _showAddReminderDialog,
        child: const Icon(Icons.add),
      ),
    );
  }
}
