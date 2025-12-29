import 'dart:convert';
import 'dart:typed_data';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:intl/intl.dart';
import 'package:saf_stream/saf_stream.dart';
import 'package:saf_util/saf_util.dart';
import 'package:shared_preferences/shared_preferences.dart';

// PDF and Sharing
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.blueGrey,
        brightness: Brightness.light,
      ),
      home: const RootWrapper(),
    );
  }
}

/* ================= ROOT WRAPPER ================= */

class RootWrapper extends StatefulWidget {
  const RootWrapper({super.key});

  @override
  State<RootWrapper> createState() => _RootWrapperState();
}

class _RootWrapperState extends State<RootWrapper> {
  bool _isLoading = true;
  String? _savedUri;

  @override
  void initState() {
    super.initState();
    _initApp();
  }

  Future<void> _initApp() async {
    final prefs = await SharedPreferences.getInstance();
    final uri = prefs.getString('saved_folder_uri');

    if (uri != null) {
      try {
        await SafUtil().list(uri);
        _savedUri = uri;
      } catch (e) {
        _savedUri = null;
      }
    }

    if (mounted) {
      setState(() {
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        backgroundColor: Color(0xFF263238),
        body: Center(child: CircularProgressIndicator(color: Colors.white)),
      );
    }

    if (_savedUri != null) {
      return TradingTrackerPage(folderUri: _savedUri!);
    } else {
      return const FolderPickerPage();
    }
  }
}

/* ================= FOLDER PICKER ================= */

class FolderPickerPage extends StatefulWidget {
  const FolderPickerPage({super.key});

  @override
  State<FolderPickerPage> createState() => _FolderPickerPageState();
}

class _FolderPickerPageState extends State<FolderPickerPage> {
  Future<void> _pickNewFolder() async {
    final pickedDir = await SafUtil().pickDirectory(persistablePermission: true);
    if (pickedDir != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('saved_folder_uri', pickedDir.uri);
      if (mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => TradingTrackerPage(folderUri: pickedDir.uri)),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.blueGrey.shade800, Colors.blueGrey.shade900],
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.account_balance_wallet, size: 60, color: Colors.white),
            const SizedBox(height: 24),
            const Text("T-Sheet Pro", style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.bold)),
            const Text("Fully Manual Ledger", style: TextStyle(color: Colors.white70, fontSize: 14)),
            const SizedBox(height: 48),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.blueGrey.shade900),
              icon: const Icon(Icons.folder_open),
              label: const Text("Select Storage Folder", style: TextStyle(fontWeight: FontWeight.bold)),
              onPressed: _pickNewFolder,
            ),
          ],
        ),
      ),
    );
  }
}

/* ================= MAIN PAGE ================= */

class TradingTrackerPage extends StatefulWidget {
  final String folderUri;
  const TradingTrackerPage({super.key, required this.folderUri});
  @override
  State<TradingTrackerPage> createState() => _TradingTrackerPageState();
}

class _TradingTrackerPageState extends State<TradingTrackerPage> {
  final morningCapCtrl = TextEditingController();
  final noteCtrl = TextEditingController();
  final manualProfitCtrl = TextEditingController();
  final manualLossCtrl = TextEditingController();
  final myShareCtrl = TextEditingController();
  final partnerShareCtrl = TextEditingController();

  final ScrollController _historyScrollController = ScrollController();

  final SafUtil saf = SafUtil();
  final SafStream safStream = SafStream();
  final dateFormatter = DateFormat('dd MMM yyyy');
  final monthFormatter = DateFormat('MMM-yyyy');
  final numFormat = NumberFormat.decimalPattern('en_IN');

  DateTime selectedDate = DateTime.now();
  List<Map<String, dynamic>> allTrades = [];
  final Set<String> _selectedDayKeys = {}; // For bulk delete

  double profit = 0, loss = 0, charges = 0, partnerShare = 0, myNetShare = 0;

  late Timer _timer;
  String _currentTime = "";

  @override
  void initState() {
    super.initState();
    if (selectedDate.weekday == DateTime.saturday) {
      selectedDate = selectedDate.subtract(const Duration(days: 1));
    } else if (selectedDate.weekday == DateTime.sunday) {
      selectedDate = selectedDate.subtract(const Duration(days: 2));
    }
    _loadAllTrades();
    _updateTime();
    _timer = Timer.periodic(const Duration(seconds: 1), (Timer t) => _updateTime());
  }

  void _updateTime() => setState(() => _currentTime = DateFormat('hh:mm:ss a').format(DateTime.now()));

  @override
  void dispose() {
    _timer.cancel();
    morningCapCtrl.dispose();
    noteCtrl.dispose();
    manualProfitCtrl.dispose();
    manualLossCtrl.dispose();
    myShareCtrl.dispose();
    partnerShareCtrl.dispose();
    _historyScrollController.dispose();
    super.dispose();
  }

  void _hideKeyboard() => FocusScope.of(context).unfocus();

  void _resetAll() {
    morningCapCtrl.clear();
    noteCtrl.clear();
    manualProfitCtrl.clear();
    manualLossCtrl.clear();
    myShareCtrl.clear();
    partnerShareCtrl.clear();
    setState(() {
      profit = 0; loss = 0; charges = 0; partnerShare = 0; myNetShare = 0;
      _selectedDayKeys.clear();
    });
    _hideKeyboard();
  }

  void _calculate({String? source}) {
    if (source == 'profit' && manualProfitCtrl.text.isNotEmpty) {
      manualLossCtrl.text = "0";
    } else if (source == 'loss' && manualLossCtrl.text.isNotEmpty) {
      manualProfitCtrl.text = "0";
    }

    profit = double.tryParse(manualProfitCtrl.text.replaceAll(',', '')) ?? 0;
    loss = double.tryParse(manualLossCtrl.text.replaceAll(',', '')) ?? 0;
    partnerShare = double.tryParse(partnerShareCtrl.text.replaceAll(',', '')) ?? 0;
    myNetShare = double.tryParse(myShareCtrl.text.replaceAll(',', '')) ?? 0;

    charges = 0;
    setState(() {});
  }

  /* ================= BULK DELETE LOGIC ================= */

  Future<void> _deleteSelectedTrades() async {
    if (_selectedDayKeys.isEmpty) return;
    final confirmed = await _showConfirmDialog(
      title: "Delete Selected?",
      content: "Permanently delete ${_selectedDayKeys.length} entries?",
      confirmColor: Colors.red,
    );
    if (!confirmed) return;

    try {
      Map<String, List<String>> byMonth = {};
      for (var key in _selectedDayKeys) {
        String month = monthFormatter.format(DateTime.parse(key));
        byMonth.putIfAbsent(month, () => []).add(key);
      }

      for (var month in byMonth.keys) {
        final fileName = 'trades_$month.json';
        final files = await saf.list(widget.folderUri);
        if (files.any((f) => f.name == fileName)) {
          final file = files.firstWhere((f) => f.name == fileName);
          final bytes = await safStream.readFileBytes(file.uri);
          List<Map<String, dynamic>> trades = List<Map<String, dynamic>>.from(jsonDecode(utf8.decode(bytes)));
          trades.removeWhere((t) => byMonth[month]!.contains(t['day']));
          await safStream.writeFileBytes(widget.folderUri, fileName, 'application/json', Uint8List.fromList(utf8.encode(jsonEncode(trades))), overwrite: true);
        }
      }
      setState(() => _selectedDayKeys.clear());
      _loadAllTrades();
      Fluttertoast.showToast(msg: "Entries deleted");
    } catch (e) {
      Fluttertoast.showToast(msg: "Bulk delete failed");
    }
  }

  Future<void> _saveTrade() async {
    if (morningCapCtrl.text.isEmpty) {
      Fluttertoast.showToast(msg: "Please fill Morning Capital");
      return;
    }

    final dayKey = DateFormat('yyyy-MM-dd').format(selectedDate);
    final bool isUpdate = allTrades.any((t) => t['day'] == dayKey);

    if (isUpdate) {
      final confirmed = await _showConfirmDialog(
        title: "Update Entry?",
        content: "Data already exists for ${dateFormatter.format(selectedDate)}. Overwrite it?",
        confirmColor: Colors.orange,
      );
      if (!confirmed) return;
    }

    try {
      final fileName = 'trades_${monthFormatter.format(selectedDate)}.json';
      List<Map<String, dynamic>> monthlyTrades = [];

      try {
        final List files = await saf.list(widget.folderUri);
        bool fileExists = files.any((f) => f.name == fileName);
        if (fileExists) {
          final file = files.firstWhere((f) => f.name == fileName);
          final bytes = await safStream.readFileBytes(file.uri);
          monthlyTrades = List<Map<String, dynamic>>.from(jsonDecode(utf8.decode(bytes)));
        }
      } catch (_) {}

      monthlyTrades.removeWhere((t) => t['day'] == dayKey);
      monthlyTrades.add({
        "date": selectedDate.toIso8601String(),
        "day": dayKey,
        "morning_capital": double.tryParse(morningCapCtrl.text.replaceAll(',', '')) ?? 0,
        "note": noteCtrl.text.trim(),
        "profit": profit,
        "loss": loss,
        "charges": charges,
        "share_given": partnerShare,
        "my_share": myNetShare,
      });

      await safStream.writeFileBytes(widget.folderUri, fileName, 'application/json', Uint8List.fromList(utf8.encode(jsonEncode(monthlyTrades))), overwrite: true);

      Fluttertoast.showToast(msg: "Saved Successfully");
      _loadAllTrades();
      _hideKeyboard();
    } catch (e) {
      Fluttertoast.showToast(msg: "Save failed.");
    }
  }

  void _loadAllTrades() async {
    allTrades.clear();
    try {
      final List files = await saf.list(widget.folderUri);
      for (final f in files) {
        if ((f.name ?? '').startsWith('trades_')) {
          final bytes = await safStream.readFileBytes(f.uri);
          allTrades.addAll(List<Map<String, dynamic>>.from(jsonDecode(utf8.decode(bytes))));
        }
      }
      allTrades.sort((a, b) => DateTime.parse(b['date']).compareTo(DateTime.parse(a['date'])));
      if (mounted) setState(() => _checkAndLoadEntryForDate());
    } catch (_) {}
  }

  void _checkAndLoadEntryForDate() {
    final dayKey = DateFormat('yyyy-MM-dd').format(selectedDate);
    final t = allTrades.firstWhere((e) => e['day'] == dayKey, orElse: () => {});
    if (t.isNotEmpty) {
      morningCapCtrl.text = numFormat.format(t['morning_capital'] ?? 0);
      noteCtrl.text = t['note'] ?? "";
      manualProfitCtrl.text = numFormat.format(t['profit'] ?? 0);
      manualLossCtrl.text = numFormat.format(t['loss'] ?? 0);
      myShareCtrl.text = numFormat.format(t['my_share'] ?? 0);
      partnerShareCtrl.text = numFormat.format(t['share_given'] ?? 0);
      _calculate();
    } else {
      _resetAll();
    }
  }

  Future<void> _changeFolder() async {
    final pickedDir = await SafUtil().pickDirectory(persistablePermission: true);
    if (pickedDir != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('saved_folder_uri', pickedDir.uri);
      if (mounted) {
        Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => TradingTrackerPage(folderUri: pickedDir.uri)));
      }
    }
  }

  /* ================= DATE DROPDOWN SELECTION ================= */

  void _showDateDropdownPicker() {
    int d = selectedDate.day;
    int m = selectedDate.month;
    int y = selectedDate.year;

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(builder: (context, setDialogState) {
          return AlertDialog(
            title: const Text("Select Date"),
            content: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                DropdownButton<int>(
                  value: d,
                  items: List.generate(31, (i) => i + 1).map((val) => DropdownMenuItem(value: val, child: Text(val.toString()))).toList(),
                  onChanged: (val) => setDialogState(() => d = val!),
                ),
                DropdownButton<int>(
                  value: m,
                  items: List.generate(12, (i) => i + 1).map((val) => DropdownMenuItem(value: val, child: Text(DateFormat('MMM').format(DateTime(2022, val))))).toList(),
                  onChanged: (val) => setDialogState(() => m = val!),
                ),
                DropdownButton<int>(
                  value: y,
                  items: List.generate(11, (i) => 2020 + i).map((val) => DropdownMenuItem(value: val, child: Text(val.toString()))).toList(),
                  onChanged: (val) => setDialogState(() => y = val!),
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text("CANCEL")),
              ElevatedButton(
                onPressed: () {
                  setState(() {
                    selectedDate = DateTime(y, m, d);
                  });
                  _checkAndLoadEntryForDate();
                  Navigator.pop(context);
                },
                child: const Text("OK"),
              )
            ],
          );
        });
      },
    );
  }

  /* ================= MONTHLY REPORT UTILS ================= */

  Future<void> _exportToPdf(String month, List<Map<String, dynamic>> data, double totalMy) async {
    try {
      final pdf = pw.Document();
      pdf.addPage(pw.Page(
          pageFormat: PdfPageFormat.a4,
          build: (pw.Context context) {
            return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text("Trading Report: $month", style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold)),
              pw.SizedBox(height: 20),
              pw.TableHelper.fromTextArray(
                headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10),
                cellStyle: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
                headers: ['Date', 'Capital', 'Note', 'Partner', 'My Share', 'P/L'],
                data: List<List<dynamic>>.generate(data.length, (index) {
                  final t = data[index];
                  return [
                    DateFormat('dd MMM yyyy (E)').format(DateTime.parse(t['date'])),
                    numFormat.format(t['morning_capital'] ?? 0),
                    t['note'] ?? '',
                    numFormat.format(t['share_given'] ?? 0),
                    numFormat.format(t['my_share'] ?? 0),
                    numFormat.format((t['profit'] ?? 0) - (t['loss'] ?? 0))
                  ];
                }),
              ),
              pw.SizedBox(height: 20),
              pw.Divider(),
              pw.Align(alignment: pw.Alignment.centerRight, child: pw.Text("Grand Total My Share: ${numFormat.format(totalMy)}", style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold))),
            ]);
          }));
      await Printing.layoutPdf(onLayout: (PdfPageFormat format) async => pdf.save());
    } catch (e) { Fluttertoast.showToast(msg: "Error generating PDF"); }
  }

  void _copyToClipboard(String month, List<Map<String, dynamic>> data, double totalMy) {
    String text = "📊 Trading Report: $month\n==============================\n";
    for (var i = 0; i < data.length; i++) {
      final t = data[i];
      text += "${i+1}. 📅 ${DateFormat('dd MMM yyyy (EEEE)').format(DateTime.parse(t['date']))}\nCap: ${numFormat.format(t['morning_capital'] ?? 0)}\n   Note: ${t['note'] ?? ''}\n   My Share: ${numFormat.format(t['my_share'] ?? 0)}\n------------------------------\n";
    }
    text += "\n✅ GRAND TOTAL MY SHARE: ${numFormat.format(totalMy)}";
    Clipboard.setData(ClipboardData(text: text));
    Fluttertoast.showToast(msg: "Report copied to clipboard");
  }

  void _shareReport(String month, double totalMy) async {
    try { await Share.share("📊 Trading Report for $month\n💰 Grand Total My Share: ${numFormat.format(totalMy)}"); } catch (e) { Fluttertoast.showToast(msg: "Share failed."); }
  }

  void _showMonthReport() {
    final currentMonth = monthFormatter.format(selectedDate);
    final monthlyData = allTrades.where((t) => monthFormatter.format(DateTime.parse(t['date'])) == currentMonth).toList();

    monthlyData.sort((a, b) => DateTime.parse(a['date']).compareTo(DateTime.parse(b['date'])));

    double totalP = 0, totalL = 0, totalPS = 0, totalMy = 0;
    for (var t in monthlyData) {
      totalP += t['profit'] ?? 0;
      totalL += t['loss'] ?? 0;
      totalPS += t['share_given'] ?? 0;
      totalMy += (t['my_share'] ?? 0);
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (context) => Scaffold(
          backgroundColor: Colors.white,
          appBar: AppBar(
            backgroundColor: Colors.blueGrey.shade900,
            foregroundColor: Colors.white,
            title: Text("Report: $currentMonth", style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            actions: [
              IconButton(icon: const Icon(Icons.copy), onPressed: () => _copyToClipboard(currentMonth, monthlyData, totalMy)),
              IconButton(icon: const Icon(Icons.share), onPressed: () => _shareReport(currentMonth, totalMy)),
              IconButton(icon: const Icon(Icons.picture_as_pdf, color: Colors.redAccent), onPressed: () => _exportToPdf(currentMonth, monthlyData, totalMy)),
            ],
          ),
          body: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.blueGrey.shade50,
                  border: Border(bottom: BorderSide(color: Colors.grey.shade300)),
                ),
                child: Column(
                  children: [
                    _reportRow("Total Profit", numFormat.format(totalP), Colors.green.shade700),
                    _reportRow("Total Loss", numFormat.format(totalL), Colors.red.shade700),
                    _reportRow("Total Charges", "0", Colors.orange.shade800),
                    const Divider(height: 20, thickness: 1),
                    _reportRow("Total Partner Share", numFormat.format(totalPS), Colors.blueGrey),
                    _reportRow("Net My Share", numFormat.format(totalMy), Colors.indigo, isBold: true, large: true),
                  ],
                ),
              ),

              Expanded(
                child: Scrollbar(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.vertical,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minWidth: MediaQuery.of(context).size.width),
                        child: DataTable(
                          columnSpacing: 10,
                          horizontalMargin: 8,
                          headingRowHeight: 55,
                          headingRowColor: WidgetStateProperty.all(Colors.blueGrey.shade100),
                          columns: const [
                            DataColumn(label: Text("Date", style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
                            DataColumn(label: Text("Capital", style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
                            DataColumn(label: Text("Note", style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
                            DataColumn(label: Text("Partner", style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
                            DataColumn(label: Text("My Share", style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
                            DataColumn(label: Text("Net P/L", style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
                          ],
                          rows: List<DataRow>.generate(monthlyData.length, (index) {
                            final t = monthlyData[index];
                            double myShareVal = t['my_share'] ?? 0;
                            double rawPL = (t['profit'] ?? 0) - (t['loss'] ?? 0);

                            return DataRow(
                              cells: [
                                DataCell(
                                  Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(DateFormat('dd MMM yyyy').format(DateTime.parse(t['date'])),
                                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900)),
                                      Text(DateFormat('EEEE').format(DateTime.parse(t['date'])),
                                          style: TextStyle(fontSize: 11, color: Colors.blueGrey.shade600, fontWeight: FontWeight.bold)),
                                    ],
                                  ),
                                ),
                                DataCell(Text(numFormat.format(t['morning_capital'] ?? 0), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900))),
                                DataCell(SizedBox(width: 80, child: Text(t['note'] ?? "", style: const TextStyle(fontSize: 14, fontStyle: FontStyle.italic)))),
                                DataCell(Text(numFormat.format(t['share_given'] ?? 0), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900))),
                                DataCell(Text(numFormat.format(myShareVal),
                                    style: TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w900,
                                        color: myShareVal >= 0 ? Colors.green.shade800 : Colors.red.shade800
                                    ))),
                                DataCell(Text(numFormat.format(rawPL),
                                    style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w900,
                                        color: rawPL >= 0 ? Colors.green : Colors.red
                                    ))),
                              ],
                            );
                          }),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _reportRow(String label, String value, Color color, {bool isBold = false, bool large = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
      Text(label, style: TextStyle(fontSize: large ? 16 : 14, fontWeight: isBold ? FontWeight.bold : FontWeight.normal)),
      Text(value, style: TextStyle(fontSize: large ? 18 : 14, fontWeight: FontWeight.bold, color: color)),
    ]),
  );

  /* ================= UI BUILD ================= */

  @override
  Widget build(BuildContext context) {
    final bool isProfitDay = profit >= loss;
    final Color primaryTheme = isProfitDay ? Colors.green : Colors.red;

    final filteredHistory = allTrades.where((t) =>
    monthFormatter.format(DateTime.parse(t['date'])) == monthFormatter.format(selectedDate)
    ).toList();

    final bool isSelectionMode = _selectedDayKeys.isNotEmpty;
    bool isAllSelected = filteredHistory.isNotEmpty && filteredHistory.every((t) => _selectedDayKeys.contains(t['day']));

    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        leading: isSelectionMode ? IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _selectedDayKeys.clear())) : null,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(isSelectionMode ? "${_selectedDayKeys.length} Selected" : "Trading Tracker", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
          if (!isSelectionMode) Text("${dateFormatter.format(DateTime.now())} | $_currentTime", style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
        ]),
        actions: isSelectionMode ? [] : [
          IconButton(
            icon: Image.asset('assets/open-folder.png', width: 26, height: 26, errorBuilder: (c,e,s) => const Icon(Icons.folder_open)),
            onPressed: _changeFolder,
            tooltip: 'Change Folder',
          ),
          IconButton(
            icon: Image.asset('assets/tradeReport.png', width: 26, height: 26, errorBuilder: (c,e,s) => const Icon(Icons.analytics_outlined)),
            onPressed: _showMonthReport,
            tooltip: 'Monthly Report',
          ),
          IconButton(
            icon: Image.asset('assets/reset.png', width: 26, height: 26, errorBuilder: (c,e,s) => const Icon(Icons.refresh)),
            onPressed: _resetAll,
            tooltip: 'Reset Fields',
          ),
          IconButton(
            icon: Image.asset('assets/calendar.png', width: 26, height: 26, errorBuilder: (c,e,s) => const Icon(Icons.calendar_today)),
            onPressed: _showDateDropdownPicker,
            tooltip: 'Select Date',
          ),
        ],
      ),
      floatingActionButton: isSelectionMode
          ? FloatingActionButton.extended(
        onPressed: _deleteSelectedTrades,
        backgroundColor: Colors.red,
        icon: const Icon(Icons.delete, color: Colors.white),
        label: const Text("DELETE ALL", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
      )
          : null,
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Column(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 15),
                  decoration: BoxDecoration(color: primaryTheme.withOpacity(0.95), borderRadius: BorderRadius.circular(15)),
                  child: Column(children: [
                    Text(DateFormat('dd MMM yyyy , EEEE').format(selectedDate), style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 5),
                    Text(isProfitDay ? "+${numFormat.format(profit)}" : "-${numFormat.format(loss)}", style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.bold)),
                    const Divider(color: Colors.white24, height: 15),
                    Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                      _summaryItem("My Share", numFormat.format(myNetShare)),
                      _summaryItem("Partner", numFormat.format(partnerShare)),
                    ])
                  ]),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(flex: 3, child: _buildField(morningCapCtrl, "Capital", Icons.account_balance_wallet_outlined, TextInputAction.next, isNumeric: true)),
                  const SizedBox(width: 10),
                  Expanded(flex: 2, child: _buildField(noteCtrl, "Note", Icons.edit_note, TextInputAction.next, isNumeric: false)),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: _buildField(manualProfitCtrl, "Profit", Icons.trending_up, TextInputAction.next, color: Colors.green.shade50, source: 'profit', isNumeric: true)),
                  const SizedBox(width: 10),
                  Expanded(child: _buildField(manualLossCtrl, "Loss", Icons.trending_down, TextInputAction.next, color: Colors.red.shade50, source: 'loss', isNumeric: true)),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: _buildField(myShareCtrl, "My Share", Icons.person_outline, TextInputAction.next, color: Colors.indigo.shade50, isNumeric: true)),
                  const SizedBox(width: 10),
                  Expanded(child: _buildField(partnerShareCtrl, "Partner Share", Icons.people_outline, TextInputAction.done, onDone: _saveTrade, color: Colors.blueGrey.shade50, isNumeric: true)),
                ]),
                const SizedBox(height: 12),
                SizedBox(width: double.infinity, height: 45, child: ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: Colors.blueGrey.shade900, foregroundColor: Colors.white), onPressed: _saveTrade, child: const Text("SAVE ENTRY", style: TextStyle(fontWeight: FontWeight.bold)))),
                const SizedBox(height: 15),
                Row(children: [
                  const Icon(Icons.history, size: 16),
                  const SizedBox(width: 8),
                  Text("SAVED HISTORY (${monthFormatter.format(selectedDate)})", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                  const Spacer(),
                  if (isSelectionMode) ...[
                    const Text("Select All", style: TextStyle(fontSize: 11, color: Colors.grey)),
                    Checkbox(
                      visualDensity: VisualDensity.compact,
                      value: isAllSelected,
                      onChanged: (val) {
                        setState(() {
                          if (val == true) {
                            for (var t in filteredHistory) _selectedDayKeys.add(t['day']);
                          } else {
                            _selectedDayKeys.clear();
                          }
                        });
                      },
                    ),
                  ]
                ]),
                const Divider(height: 10),
              ],
            ),
          ),

          Expanded(
            child: Scrollbar(
              controller: _historyScrollController,
              thumbVisibility: true,
              thickness: 6,
              radius: const Radius.circular(10),
              child: ListView.builder(
                controller: _historyScrollController,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                physics: const AlwaysScrollableScrollPhysics(),
                itemCount: filteredHistory.length,
                itemBuilder: (context, index) {
                  final t = filteredHistory[index];
                  final bool isSelected = _selectedDayKeys.contains(t['day']);
                  final bool isPositive = (t['profit'] ?? 0) >= (t['loss'] ?? 0);
                  final String displayDate = DateFormat('dd MMM yyyy , EEEE').format(DateTime.parse(t['date']));

                  return Card(
                      elevation: 0,
                      color: isSelected ? Colors.red.shade50 : Colors.white,
                      margin: const EdgeInsets.only(bottom: 10),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(color: isSelected ? Colors.red.shade200 : Colors.grey.shade200)
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: ListTile(
                          dense: false,
                          leading: isSelectionMode
                              ? Checkbox(
                              value: isSelected,
                              onChanged: (val) {
                                setState(() => val == true ? _selectedDayKeys.add(t['day']) : _selectedDayKeys.remove(t['day']));
                              }
                          )
                              : CircleAvatar(
                            backgroundColor: isPositive ? Colors.green.shade50 : Colors.red.shade50,
                            child: Icon(
                                isPositive ? Icons.trending_up : Icons.trending_down,
                                color: isPositive ? Colors.green : Colors.red
                            ),
                          ),
                          title: Text(
                              displayDate,
                              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14)
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                "Cap: ${numFormat.format(t['morning_capital'] ?? 0)}",
                                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.grey),
                              ),
                              if (t['note'] != null && t['note'].toString().isNotEmpty)
                                Text("note: ""${t['note']}", style: const TextStyle(fontSize: 13, fontStyle: FontStyle.italic, color: Colors.blueGrey)),
                            ],
                          ),
                          trailing: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                isPositive ? "+${numFormat.format(t['profit'] ?? 0)}" : "-${numFormat.format(t['loss'] ?? 0)}",
                                style: TextStyle(
                                    color: isPositive ? Colors.green.shade700 : Colors.red.shade700,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 16
                                ),
                              ),
                              const Text("Net P/L", style: TextStyle(fontSize: 12, color: Colors.grey)),
                            ],
                          ),
                          onTap: () {
                            if (isSelectionMode) {
                              setState(() => isSelected ? _selectedDayKeys.remove(t['day']) : _selectedDayKeys.add(t['day']));
                            } else {
                              setState(() => selectedDate = DateTime.parse(t['date']));
                              _checkAndLoadEntryForDate();
                            }
                          },
                          onLongPress: () {
                            if (!isSelectionMode) {
                              setState(() => _selectedDayKeys.add(t['day']));
                            }
                          },
                        ),
                      )
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  /* ================= BUILD HELPERS ================= */

  Widget _summaryItem(String label, String value) => Column(children: [
    Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
    Text(value, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
  ]);

  Widget _buildField(TextEditingController ctrl, String label, IconData icon, TextInputAction action, {Color? color, String? source, required bool isNumeric, VoidCallback? onDone}) {
    return Container(
      decoration: BoxDecoration(color: color ?? Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.grey.shade300)),
      child: TextField(
        controller: ctrl,
        keyboardType: isNumeric ? TextInputType.number : TextInputType.text,
        textInputAction: action,
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
        decoration: InputDecoration(
          prefixIcon: Icon(icon, size: 20),
          labelText: label,
          labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.normal),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        ),
        onChanged: (_) => _calculate(source: source),
        onSubmitted: (_) { if (onDone != null) onDone(); },
      ),
    );
  }

  Future<bool> _showConfirmDialog({required String title, required String content, Color? confirmColor}) async {
    return await showDialog(context: context, builder: (context) => AlertDialog(
      title: Text(title), content: Text(content),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text("CANCEL")),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: confirmColor ?? Colors.blueGrey),
          onPressed: () => Navigator.pop(context, true),
          child: const Text("PROCEED", style: TextStyle(color: Colors.white)),
        ),
      ],
    )) ?? false;
  }
}