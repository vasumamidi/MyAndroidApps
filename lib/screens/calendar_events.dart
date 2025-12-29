import 'package:flutter/material.dart';
import 'package:table_calendar/table_calendar.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'package:intl/intl.dart';
import 'dart:async';
import 'dart:math';
import 'package:fluttertoast/fluttertoast.dart';

void main() {
  runApp(const MyApp());
}

/* ------------------- APP ROOT ------------------- */
class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Calendar & Events',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        primarySwatch: Colors.indigo,
        snackBarTheme: SnackBarThemeData(
          backgroundColor: Colors.indigo.shade700,
          contentTextStyle: const TextStyle(color: Colors.white),
        ),
        textTheme: const TextTheme(
          headlineSmall: TextStyle(fontWeight: FontWeight.bold),
          bodyMedium: TextStyle(fontSize: 16),
        ),
      ),
      home: const CalendarScreen(),
    );
  }
}

/* ------------------- MODEL ------------------- */
class Event {
  final int? id;
  final String title;
  final DateTime dateTime;
  Event({this.id, required this.title, required this.dateTime});
  Map<String, dynamic> toMap() => {
    'id': id,
    'title': title,
    'dateTime': dateTime.toIso8601String(),
  };
  static Event fromMap(Map<String, dynamic> map) => Event(
    id: map['id'],
    title: map['title'],
    dateTime: DateTime.parse(map['dateTime']),
  );
}

/* ------------------- DATABASE ------------------- */
class EventDatabase {
  static final EventDatabase instance = EventDatabase._init();
  static Database? _database;
  EventDatabase._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    final dbPath = await getDatabasesPath();
    final path = p.join(dbPath, 'events.db');
    _database = await openDatabase(path, version: 1, onCreate: _createDB);
    return _database!;
  }

  Future _createDB(Database db, int version) async {
    await db.execute('''
      CREATE TABLE events(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT,
        dateTime TEXT
      )
    ''');
  }

  Future<void> updateEvent(Event event) async {
    final db = await instance.database;
    await db.update(
      'events',
      event.toMap(),
      where: 'id = ?',
      whereArgs: [event.id],
    );
  }

  Future<void> insertEvent(Event event) async {
    final db = await instance.database;
    await db.insert(
      'events',
      event.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Event>> searchEvents(String query) async {
    final db = await instance.database;
    final maps = await db.query(
      'events',
      where: 'title LIKE ?',
      whereArgs: ['%$query%'],
    );
    return List.generate(maps.length, (i) => Event.fromMap(maps[i]));
  }

  Future<List<Event>> getEventsByDate(DateTime date) async {
    final db = await instance.database;
    final maps = await db.query(
      'events',
      where: "dateTime LIKE ?",
      whereArgs: ['${DateFormat('yyyy-MM-dd').format(date)}%'],
    );
    return List.generate(maps.length, (i) => Event.fromMap(maps[i]));
  }

  Future<List<Event>> getEventsBetween(DateTime start, DateTime end) async {
    final db = await instance.database;
    final maps = await db.query(
      'events',
      where: "dateTime BETWEEN ? AND ?",
      whereArgs: [start.toIso8601String(), end.toIso8601String()],
    );
    return List.generate(maps.length, (i) => Event.fromMap(maps[i]));
  }

  Future<void> deleteEvent(int id) async {
    final db = await instance.database;
    await db.delete('events', where: 'id = ?', whereArgs: [id]);
  }
}

/* ------------------- CALENDAR SCREEN ------------------- */
class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});
  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  late DateTime _focusedDay;
  DateTime? _selectedDay;
  Map<DateTime, List<Event>> _events = {}; // date (no time) to events
  late Timer _timer;
  DateTime _now = DateTime.now();
  bool _loading = false;

  Timer? _debounce;

  final List<Color> eventColors = [
    Colors.red,
    Colors.blue,
    Colors.green,
    Colors.orange,
    Colors.purple,
    Colors.teal,
  ];

  Set<int> _selectedEventIds = {};
  bool get _selectionMode => _selectedEventIds.isNotEmpty;

  bool _isAllSelected() {
    final dayEvents = _getEventsForDay(_selectedDay!);
    if (dayEvents.isEmpty) return false;
    return _selectedEventIds.length == dayEvents.length;
  }

  DateTime _truncateDate(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

  @override
  void initState() {
    super.initState();
    _focusedDay = DateTime.now();
    _selectedDay = _focusedDay;
    _loadEventsForMonth(_focusedDay);
    _loadEventsForDay(_selectedDay!);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() {
        _now = DateTime.now();
      });
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _loadEventsForDay(DateTime day) async {
    setState(() {
      _loading = true;
    });
    try {
      final events = await EventDatabase.instance.getEventsByDate(day);
      setState(() {
        _events[_truncateDate(day)] = events;
      });
    } finally {
      setState(() {
        _loading = false;
      });
    }
  }

  Future<void> _loadEventsForMonth(DateTime focusedDay) async {
    setState(() {
      _loading = true;
    });

    final firstDayOfMonth = DateTime(focusedDay.year, focusedDay.month, 1);
    final lastDayOfMonth = DateTime(focusedDay.year, focusedDay.month + 1, 0);

    final events = await EventDatabase.instance.getEventsBetween(
      firstDayOfMonth,
      lastDayOfMonth.add(const Duration(days: 1)),
    );

    final Map<DateTime, List<Event>> newEvents = {};
    for (var event in events) {
      final day = _truncateDate(event.dateTime);
      if (newEvents[day] == null) newEvents[day] = [];
      newEvents[day]!.add(event);
    }

    setState(() {
      _events = newEvents;
      _loading = false;
    });
  }

  List<Event> _getEventsForDay(DateTime day) {
    return _events[_truncateDate(day)] ?? [];
  }

  void _toggleSelection(int eventId) {
    setState(() {
      if (_selectedEventIds.contains(eventId)) {
        _selectedEventIds.remove(eventId);
      } else {
        _selectedEventIds.add(eventId);
      }
    });
  }

  void _clearSelection() {
    setState(() {
      _selectedEventIds.clear();
    });
  }

  Future<void> _deleteSelectedEvents() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${_selectedEventIds.length} events?'),
        content: const Text(
          'Are you sure you want to delete the selected events?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm ?? false) {
      for (var eventId in _selectedEventIds) {
        await EventDatabase.instance.deleteEvent(eventId);
      }
      _clearSelection();
      await _loadEventsForMonth(_focusedDay);
      await _loadEventsForDay(_selectedDay!);

      _showToast("Selected events deleted");
    }
  }

  void _addEvent() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => EventFormScreen(selectedDate: _selectedDay!),
      ),
    );
    if (result == true) {
      await _loadEventsForMonth(_focusedDay);
      await _loadEventsForDay(_selectedDay!);
      _showToast("Event added successfully!");
    }
  }

  void _deleteEvent(int id) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Event?'),
        content: const Text('Are you sure you want to delete this event?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm ?? false) {
      await EventDatabase.instance.deleteEvent(id);
      await _loadEventsForMonth(_focusedDay);
      await _loadEventsForDay(_selectedDay!);
      _showToast("Event deleted successfully!");
    }
  }

  void _goToToday() {
    setState(() {
      _focusedDay = DateTime.now();
      _selectedDay = DateTime.now();
    });
    _loadEventsForMonth(_focusedDay);
    _loadEventsForDay(_selectedDay!);
  }

  Future<void> _pickCustomDateNew() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _focusedDay,
      firstDate: DateTime(1900),
      lastDate: DateTime(2100),
      initialEntryMode: DatePickerEntryMode.calendarOnly,
    );
    if (picked != null) {
      setState(() {
        _focusedDay = picked;
        _selectedDay = picked;
      });
      _loadEventsForMonth(picked);
      _loadEventsForDay(picked);
    }
  }

  void _onDaySelected(DateTime selectedDay, DateTime focusedDay) {
    if (_selectionMode) _clearSelection();
    setState(() {
      _selectedDay = selectedDay;
      _focusedDay = focusedDay;
    });

    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      _loadEventsForDay(selectedDay);
    });
  }

  void _showToast(String message) {
    Fluttertoast.showToast(
      msg: message,
      toastLength: Toast.LENGTH_SHORT,
      gravity: ToastGravity.BOTTOM,
      backgroundColor: Colors.black87,
      textColor: Colors.white,
      fontSize: 16.0,
    );
  }

  Widget _buildEventList() {
    final events = _getEventsForDay(_selectedDay!);

    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (events.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: Text(
            'No events for this day.',
            style: TextStyle(fontSize: 16, fontStyle: FontStyle.italic),
          ),
        ),
      );
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      child: ListView.builder(
        key: ValueKey(_selectedDay),
        itemCount: events.length,
        itemBuilder: (context, index) {
          final event = events[index];
          final isSelected = _selectedEventIds.contains(event.id);
          return AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            color: isSelected ? Colors.teal.shade100 : null,
            child: GestureDetector(
              onLongPress: () => _toggleSelection(event.id!),
              onTap: () {
                if (_selectionMode) _toggleSelection(event.id!);
              },
              child: Card(
                elevation: 3,
                margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                child: ListTile(
                  title:
                  Text(event.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(DateFormat('hh:mm a').format(event.dateTime)),
                  trailing: !_selectionMode
                      ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.edit, color: Colors.blue),
                        tooltip: 'Edit Event',
                        onPressed: () async {
                          final updated = await Navigator.push<bool>(
                            context,
                            MaterialPageRoute(
                              builder: (context) => EventFormScreen(
                                selectedDate: event.dateTime,
                                existingEvent: event,
                              ),
                            ),
                          );
                          if (updated == true) {
                            await _loadEventsForMonth(_focusedDay);
                            await _loadEventsForDay(_selectedDay!);
                            _showToast("Event updated successfully!");
                          }
                        },
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete, color: Colors.redAccent),
                        tooltip: 'Delete Event',
                        onPressed: () => _deleteEvent(event.id!),
                      ),
                    ],
                  )
                      : isSelected
                      ? const Icon(Icons.check_circle, color: Colors.teal)
                      : const Icon(Icons.radio_button_unchecked, color: Colors.grey),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _calendarBuilders() {
    return TableCalendar(
      firstDay: DateTime.utc(1900, 1, 1),
      lastDay: DateTime.utc(2100, 12, 31),
      focusedDay: _focusedDay,
      selectedDayPredicate: (day) => isSameDay(_selectedDay, day),
      calendarStyle: const CalendarStyle(
        outsideDaysVisible: false, // Hide days from previous/next month
        todayDecoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          border: Border.fromBorderSide(
            BorderSide(color: Colors.black, width: 2),
          ),
        ),
        todayTextStyle: TextStyle(
          color: Colors.black,
          fontWeight: FontWeight.bold,
        ),
        selectedDecoration: BoxDecoration(
          color: Colors.teal,
          shape: BoxShape.circle,
        ),
        selectedTextStyle: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
        ),
      ),
      eventLoader: _getEventsForDay,
      onDaySelected: _onDaySelected,
      onDayLongPressed: (selectedDay, focusedDay) {
        setState(() {
          _selectedDay = selectedDay;
          _focusedDay = focusedDay;
        });
        _addEvent();
      },
      onPageChanged: (focusedDay) {
        setState(() {
          _focusedDay = focusedDay;
        });
        _loadEventsForMonth(focusedDay);
      },
      availableCalendarFormats: const {CalendarFormat.month: 'Month'},
      calendarBuilders: CalendarBuilders(
        markerBuilder: (context, day, events) {
          if (events.isEmpty) return null;
          final int count = events.length;
          if (count > 6) {
            return Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: Colors.teal,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Text(
                '$count',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            );
          } else {
            final double radius = 18;
            final double angleStep = 2 * pi / count;
            return SizedBox(
              width: 40,
              height: 100,
              child: Stack(
                alignment: Alignment.center,
                children: List.generate(count, (i) {
                  final color = eventColors[i % eventColors.length];
                  return Transform.translate(
                    offset: Offset(
                      radius * cos(angleStep * i),
                      radius * sin(angleStep * i),
                    ),
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                  );
                }),
              ),
            );
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.indigo.shade700, // Indigo shade app bar color
        title: _selectionMode
            ? Text(
          '${_selectedEventIds.length} selected',
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 20,
          ),
        )
            : Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "Calendar & Events",
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 20,
                color: Colors.white,
              ),
            ),
            Text(
              DateFormat('dd  MMM  EEE  yyyy    hh:mm:ss a').format(_now),
              style: const TextStyle(fontSize: 14, color: Colors.white),
            ),
          ],
        ),
        actions: _selectionMode
            ? [
          IconButton(
            icon: Icon(
              _isAllSelected() ? Icons.select_all_outlined : Icons.select_all,
            ),
            tooltip: _isAllSelected() ? 'Unselect All' : 'Select All',
            onPressed: () {
              final dayEvents = _getEventsForDay(_selectedDay!);
              setState(() {
                if (_isAllSelected()) {
                  _selectedEventIds.clear();
                } else {
                  _selectedEventIds = dayEvents.map((e) => e.id!).toSet();
                }
              });
            },
          ),
          IconButton(
            icon: const Icon(Icons.delete),
            tooltip: 'Delete Selected Events',
            onPressed: _deleteSelectedEvents,
          ),
        ]
            : [
          IconButton(
            icon: const Icon(Icons.search, color: Colors.white),
            tooltip: 'Search Events',
            onPressed: () async {
              final bool? didChange = await Navigator.push<bool>(
                context,
                MaterialPageRoute(
                  builder: (context) => const EventSearchScreen(),
                ),
              );
              if (didChange == true) {
                // Reload events for focused month and selected day
                await _loadEventsForMonth(_focusedDay);
                await _loadEventsForDay(_selectedDay!);
              }
            },
          ),
          IconButton(
            icon: const Icon(
              Icons.calendar_today_outlined,
              color: Colors.white,
            ),
            tooltip: 'Default DatePicker (Calendar Mode)',
            onPressed: _pickCustomDateNew,
          ),
          IconButton(
            icon: const Icon(Icons.today, color: Colors.white),
            tooltip: 'Go to Today',
            onPressed: _goToToday,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: _calendarBuilders(),
          ),
          const SizedBox(height: 10),
          Expanded(child: _buildEventList()),
        ],
      ),
      floatingActionButton: !_selectionMode
          ? FloatingActionButton(
        onPressed: _addEvent,
        tooltip: 'Add Event',
        child: const Icon(Icons.add),
      )
          : null,
    );
  }
}

/* ------------------- EVENT SEARCH SCREEN ------------------- */
class EventSearchScreen extends StatefulWidget {
  const EventSearchScreen({super.key});
  @override
  State<EventSearchScreen> createState() => _EventSearchScreenState();
}

class _EventSearchScreenState extends State<EventSearchScreen> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  List<Event> _searchResults = [];
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    // Auto focus to open keyboard
    WidgetsBinding.instance.addPostFrameCallback((_) {
      FocusScope.of(context).requestFocus(_focusNode);
      // Load all events initially
      _performSearch('');
    });
  }

  Future<void> _performSearch(String query) async {
    setState(() {
      _isLoading = true;
    });
    final results = await EventDatabase.instance.searchEvents(query);
    setState(() {
      _searchResults = results;
      _isLoading = false;
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Search Events')),
      body: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            TextField(
              controller: _searchController,
              focusNode: _focusNode,
              decoration: const InputDecoration(
                labelText: 'Enter event title',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
              onChanged: _performSearch,
              textInputAction: TextInputAction.search,
            ),
            const SizedBox(height: 12),
            _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _searchResults.isEmpty
                ? const Padding(
              padding: EdgeInsets.all(16),
              child: Text('No events found.'),
            )
                : Expanded(
              child: ListView.builder(
                itemCount: _searchResults.length,
                itemBuilder: (context, index) {
                  final event = _searchResults[index];
                  return ListTile(
                    title: Text(event.title),
                    subtitle: Text(
                      DateFormat('yyyy-MM-dd hh:mm a').format(event.dateTime),
                    ),
                    onTap: () {
                      Navigator.pop(context, event);
                    },
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(
                            Icons.edit,
                            color: Colors.blue,
                          ),
                          tooltip: 'Edit Event',
                          onPressed: () async {
                            final updated = await Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => EventFormScreen(
                                  selectedDate: event.dateTime,
                                  existingEvent: event,
                                ),
                              ),
                            );
                            if (updated == true) {
                              _performSearch(_searchController.text);
                              Navigator.pop(
                                context,
                                true,
                              ); // Notify CalendarScreen about the change
                            }
                          },
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.delete,
                            color: Colors.redAccent,
                          ),
                          tooltip: 'Delete Event',
                          onPressed: () async {
                            final confirm = await showDialog<bool>(
                              context: context,
                              builder: (context) => AlertDialog(
                                title: const Text('Delete Event?'),
                                content: const Text(
                                  'Are you sure you want to delete this event?',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(context, false),
                                    child: const Text('Cancel'),
                                  ),
                                  TextButton(
                                    onPressed: () => Navigator.pop(context, true),
                                    child: const Text('Delete'),
                                  ),
                                ],
                              ),
                            );
                            if (confirm ?? false) {
                              await EventDatabase.instance.deleteEvent(event.id!);
                              Fluttertoast.showToast(
                                msg: "Event deleted successfully!",
                                toastLength: Toast.LENGTH_SHORT,
                                gravity: ToastGravity.BOTTOM,
                                backgroundColor: Colors.black87,
                                textColor: Colors.white,
                                fontSize: 16.0,
                              );
                              _performSearch(_searchController.text);
                              Navigator.pop(
                                context,
                                true,
                              ); // Notify CalendarScreen about the deletion
                            }
                          },
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/* ------------------- EVENT FORM SCREEN ------------------- */
class EventFormScreen extends StatefulWidget {
  final DateTime selectedDate;
  final Event? existingEvent; // Optional for editing
  const EventFormScreen({
    super.key,
    required this.selectedDate,
    this.existingEvent,
  });
  @override
  State<EventFormScreen> createState() => _EventFormScreenState();
}

class _EventFormScreenState extends State<EventFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _titleController = TextEditingController();
  late DateTime _pickedDateTime;
  final FocusNode _titleFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    if (widget.existingEvent != null) {
      _pickedDateTime = widget.existingEvent!.dateTime;
      _titleController.text = widget.existingEvent!.title;
    } else {
      _pickedDateTime = widget.selectedDate;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      FocusScope.of(context).requestFocus(_titleFocusNode);
    });
  }

  @override
  void dispose() {
    _titleFocusNode.dispose();
    _titleController.dispose();
    super.dispose();
  }

  Future<void> _pickYearMonth() async {
    int selectedYear = _pickedDateTime.year;
    int selectedMonth = _pickedDateTime.month;
    await showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Select Year & Month'),
          content: StatefulBuilder(
            builder: (context, setState) {
              return SizedBox(
                height: 160,
                child: Column(
                  children: [
                    DropdownButton<int>(
                      value: selectedYear,
                      items: List.generate(101, (index) => 2000 + index)
                          .map(
                            (year) => DropdownMenuItem(
                          value: year,
                          child: Text(year.toString()),
                        ),
                      )
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setState(() {
                            selectedYear = val;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    DropdownButton<int>(
                      value: selectedMonth,
                      items: List.generate(12, (index) => index + 1)
                          .map(
                            (month) => DropdownMenuItem(
                          value: month,
                          child: Text(
                            DateFormat.MMMM().format(DateTime(0, month)),
                          ),
                        ),
                      )
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setState(() {
                            selectedMonth = val;
                          });
                        }
                      },
                    ),
                  ],
                ),
              );
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                setState(() {
                  int day = _pickedDateTime.day;
                  int daysInMonth = DateTime(
                    selectedYear,
                    selectedMonth == 12 ? 13 : selectedMonth + 1,
                    0,
                  ).day;
                  if (day > daysInMonth) day = daysInMonth;
                  _pickedDateTime = DateTime(
                    selectedYear,
                    selectedMonth,
                    day,
                    _pickedDateTime.hour,
                    _pickedDateTime.minute,
                  );
                });
              },
              child: const Text('OK'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _pickTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_pickedDateTime),
    );
    if (time != null) {
      setState(() {
        _pickedDateTime = DateTime(
          _pickedDateTime.year,
          _pickedDateTime.month,
          _pickedDateTime.day,
          time.hour,
          time.minute,
        );
      });
    }
  }

  Future<void> _pickDay() async {
    final pickedDay = await showDatePicker(
      context: context,
      initialDate: _pickedDateTime,
      firstDate: DateTime(_pickedDateTime.year, _pickedDateTime.month, 1),
      lastDate: DateTime(_pickedDateTime.year, _pickedDateTime.month + 1, 0),
    );
    if (pickedDay != null) {
      setState(() {
        _pickedDateTime = DateTime(
          _pickedDateTime.year,
          _pickedDateTime.month,
          pickedDay.day,
          _pickedDateTime.hour,
          _pickedDateTime.minute,
        );
      });
    }
  }

  void _saveEvent() async {
    if (_formKey.currentState!.validate()) {
      final event = Event(
        id: widget.existingEvent?.id, // Preserve id for edit
        title: _titleController.text,
        dateTime: _pickedDateTime,
      );
      if (widget.existingEvent == null) {
        await EventDatabase.instance.insertEvent(event);
      } else {
        await EventDatabase.instance.updateEvent(event);
      }
      if (mounted) Navigator.pop(context, true); // Return true after save
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Add Event")),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _titleController,
                focusNode: _titleFocusNode,
                decoration: const InputDecoration(
                  labelText: "Event Title",
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.event_note),
                ),
                validator: (value) =>
                value == null || value.isEmpty ? "Enter title" : null,
                autofocus: true,
                keyboardType: TextInputType.text,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 24),
              Text(
                "Year and Month",
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.calendar_view_month),
                label: Text(DateFormat('yyyy-MM').format(_pickedDateTime)),
                onPressed: _pickYearMonth,
              ),
              const SizedBox(height: 24),
              Text(
                "Day",
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _pickDay,
                child: Text(DateFormat('dd').format(_pickedDateTime)),
              ),
              const SizedBox(height: 24),
              Text(
                "Time",
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.access_time),
                label: Text(DateFormat('hh:mm a').format(_pickedDateTime)),
                onPressed: _pickTime,
              ),
              const SizedBox(height: 40),
              ElevatedButton(
                onPressed: _saveEvent,
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                child: const Text("Save Event"),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
