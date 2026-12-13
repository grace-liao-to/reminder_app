import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:audioplayers/audioplayers.dart';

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

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'scheduledTime': scheduledTime.toIso8601String(),
    'repeatType': repeatType.index,
  };

  factory Reminder.fromJson(Map<String, dynamic> json) => Reminder(
    id: json['id'],
    title: json['title'],
    scheduledTime: DateTime.parse(json['scheduledTime']),
    repeatType: RepeatType.values[json['repeatType']],
  );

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
  late final AudioPlayer _audioPlayer;

  RingingController() {
    _audioPlayer = AudioPlayer();
  }

  void startRinging(String reminderTitle, Function(String) updateUI) async {
    int ringCount = 1;
    updateUI(
      '🔔 Ringing started for: $reminderTitle\nPlaying ring 1 of $maxRings...',
    );

    try {
      await _audioPlayer.play(
        UrlSource(
          'https://actions.google.com/sounds/v1/alarms/digital_watch_alarm_long.ogg',
        ),
        volume: 0.8,
      );
    } catch (e) {
      print('Audio Play Error: $e');
    }

    final totalCycle = Duration(seconds: ringDurationSeconds + intervalSeconds);

    _timer = Timer.periodic(totalCycle, (timer) {
      ringCount++;
      if (ringCount <= maxRings) {
        updateUI('🔔 Playing ring $ringCount of $maxRings for: $reminderTitle');
        try {
          _audioPlayer.play(
            UrlSource(
              'https://actions.google.com/sounds/v1/alarms/digital_watch_alarm_long.ogg',
            ),
            volume: 0.5,
          );
        } catch (e) {
          print('Audio Play Error: $e');
        }
      } else {
        timer.cancel();
        _audioPlayer.stop();
        updateUI('⏹ All $maxRings rings finished for: $reminderTitle');
      }
    });
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _audioPlayer.dispose();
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
  Timer? _checkTimer;
  bool _showOnlyRecurring = false;

  @override
  void initState() {
    super.initState();
    _loadReminders();
    _startBackgroundCheck();
  }

  void _startBackgroundCheck() {
    _checkTimer = Timer.periodic(const Duration(minutes: 1), (timer) {
      final now = DateTime.now();
      for (var reminder in _reminders) {
        final next = reminder.nextOccurrence(now);
        if (next != null) {
          final difference = next.difference(now).inMinutes;
          if (difference == 0) {
            _triggerRing(reminder);
            break;
          }
        }
      }
    });
  }

  void _triggerRing(Reminder reminder) {
    _controller.startRinging(reminder.title, (status) {
      if (mounted) {
        setState(() {
          _statusMessage = status;
        });
      }
    });
  }

  Future<void> _loadReminders() async {
    final prefs = await SharedPreferences.getInstance();
    final String? storedData = prefs.getString('saved_reminders');

    if (storedData != null) {
      try {
        final List<dynamic> decoded = jsonDecode(storedData);
        setState(() {
          _reminders.clear();
          _reminders.addAll(
            decoded.map((item) => Reminder.fromJson(item)).toList(),
          );
          _statusMessage = 'Loaded ${_reminders.length} saved reminders.';
        });
        _checkMissedReminders();
      } catch (e) {
        setState(() {
          _statusMessage = 'Error loading reminders.';
        });
      }
    } else {
      _loadSampleReminders();
    }
  }

  void _checkMissedReminders() {
    final now = DateTime.now();
    List<Reminder> missed = [];

    for (var reminder in _reminders) {
      if (reminder.repeatType == RepeatType.none &&
          reminder.scheduledTime.isBefore(now)) {
        if (now.difference(reminder.scheduledTime).inMinutes < 5) {
          missed.add(reminder);
        }
      }
    }

    if (missed.isNotEmpty && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Missed Reminder'),
            content: Text(
              'You missed: ${missed.map((r) => r.title).join(", ")}',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      });
    }
  }

  Future<void> _saveReminders() async {
    final prefs = await SharedPreferences.getInstance();
    final String encoded = jsonEncode(
      _reminders.map((r) => r.toJson()).toList(),
    );
    await prefs.setString('saved_reminders', encoded);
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
    _saveReminders();
    _checkMissedReminders();
  }

  void _deleteReminder(Reminder reminder) {
    setState(() {
      _reminders.remove(reminder);
      _statusMessage = 'Deleted: ${reminder.title}';
    });
    _saveReminders();
  }

  void _showAddOrEditDialog({Reminder? reminderToEdit}) {
    final titleController = TextEditingController(
      text: reminderToEdit != null ? reminderToEdit.title : '',
    );
    RepeatType selectedRepeat = reminderToEdit != null
        ? reminderToEdit.repeatType
        : RepeatType.none;
    TimeOfDay selectedTime = reminderToEdit != null
        ? TimeOfDay(
            hour: reminderToEdit.scheduledTime.hour,
            minute: reminderToEdit.scheduledTime.minute,
          )
        : TimeOfDay.now();

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(
                reminderToEdit == null ? 'New Reminder' : 'Edit Reminder',
              ),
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
                            if (picked != null) {
                              final now = DateTime.now();
                              final selectedDateTime = DateTime(
                                now.year,
                                now.month,
                                now.day,
                                picked.hour,
                                picked.minute,
                              );
                              if (selectedDateTime.isBefore(now)) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Cannot select a time in the past',
                                    ),
                                    backgroundColor: Colors.red,
                                  ),
                                );
                              } else {
                                setDialogState(() {
                                  selectedTime = picked;
                                });
                              }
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
                    final scheduled = DateTime(
                      now.year,
                      now.month,
                      now.day,
                      selectedTime.hour,
                      selectedTime.minute,
                    );

                    setState(() {
                      if (reminderToEdit == null) {
                        final newReminder = Reminder(
                          id: DateTime.now().millisecondsSinceEpoch.toString(),
                          title: titleController.text.trim(),
                          scheduledTime: scheduled,
                          repeatType: selectedRepeat,
                        );
                        _reminders.add(newReminder);
                        _statusMessage = 'Added: ${newReminder.title}';
                      } else {
                        final index = _reminders.indexOf(reminderToEdit);
                        if (index != -1) {
                          _reminders[index] = Reminder(
                            id: reminderToEdit.id,
                            title: titleController.text.trim(),
                            scheduledTime: scheduled,
                            repeatType: selectedRepeat,
                          );
                          _statusMessage = 'Edited: ${reminderToEdit.title}';
                        }
                      }
                    });

                    _saveReminders();
                    Navigator.pop(context);
                  },
                  child: Text(reminderToEdit == null ? 'Add' : 'Save'),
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
    _triggerRing(reminder);
  }

  @override
  void dispose() {
    _checkTimer?.cancel();
    _controller.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final displayedReminders = _reminders.where((r) {
      if (_showOnlyRecurring) {
        return r.repeatType != RepeatType.none;
      } else {
        return r.repeatType == RepeatType.none;
      }
    }).toList();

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
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ChoiceChip(
                label: const Text('Once'),
                selected: !_showOnlyRecurring,
                onSelected: (selected) {
                  if (selected) {
                    setState(() => _showOnlyRecurring = false);
                  }
                },
              ),
              const SizedBox(width: 10),
              ChoiceChip(
                label: const Text('Recurring'),
                selected: _showOnlyRecurring,
                onSelected: (selected) {
                  if (selected) {
                    setState(() => _showOnlyRecurring = true);
                  }
                },
              ),
            ],
          ),
          Expanded(
            child: ListView.builder(
              itemCount: displayedReminders.length,
              itemBuilder: (context, index) {
                final item = displayedReminders[index];
                final nextTime = item.nextOccurrence(DateTime.now());
                return ListTile(
                  title: Text(item.title),
                  subtitle: Text(
                    'Repeat: ${item.repeatType.name.toUpperCase()} | Next: ${nextTime != null ? nextTime.toString().substring(0, 16) : "Expired"}',
                  ),
                  onTap: () => _showAddOrEditDialog(reminderToEdit: item),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.notifications_active),
                        onPressed: () => _testRing(item),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete, color: Colors.red),
                        onPressed: () => _deleteReminder(item),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showAddOrEditDialog(),
        child: const Icon(Icons.add),
      ),
    );
  }
}
