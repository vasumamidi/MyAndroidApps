import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SalaryAgeCalculatorScreen extends StatefulWidget {
  const SalaryAgeCalculatorScreen({super.key});

  @override
  State<SalaryAgeCalculatorScreen> createState() => _SalaryAgeCalculatorScreenState();
}

class _SalaryAgeCalculatorScreenState extends State<SalaryAgeCalculatorScreen> {
  // SALARY FIELDS
  final TextEditingController _salaryController = TextEditingController();
  double? fullSalary;
  Map<int, List<double>> results = {};
  Timer? _debounce;
  int selectedSalaryMonth = DateTime.now().month;
  int maxLop = 10;

  final List<int> maxLopOptions = List.generate(32, (i) => i);
  final Map<int, String> monthsMap = const {
    1: 'January', 2: 'February', 3: 'March', 4: 'April',
    5: 'May', 6: 'June', 7: 'July', 8: 'August',
    9: 'September', 10: 'October', 11: 'November', 12: 'December',
  };
  final NumberFormat currencyFormat = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
  final String _salaryPrefKey = 'saved_full_salary';

  // AGE/DOB FIELDS (DROPDOWN SELECTION)
  int? selDay = 1;
  int? selMonth = 1;
  int? selYear = 2000;

  final List<int> daysList = List.generate(31, (i) => i + 1);
  final List<int> yearsList = List.generate(126, (i) => DateTime.now().year - i);

  int? _ageYears, _ageMonths, _ageDays;
  int? _totalMonths, _totalWeeks, _totalDays, _totalHours;

  @override
  void initState() {
    super.initState();
    _salaryController.addListener(_onSalaryChanged);
    _loadSavedSalary();
    _calculateAge(); // Initial calculation
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _salaryController.dispose();
    super.dispose();
  }

  // ---- SALARY LOGIC ----

  void _onSalaryChanged() {
    if (_debounce?.isActive ?? false) _debounce!.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () {
      String rawText = _salaryController.text.replaceAll(',', '');
      if (rawText.isEmpty) return;

      final number = double.tryParse(rawText);
      if (number != null) {
        final formatted = NumberFormat.decimalPattern('en_IN').format(number);
        if (formatted != _salaryController.text) {
          _salaryController.value = TextEditingValue(
            text: formatted,
            selection: TextSelection.collapsed(offset: formatted.length),
          );
        }
      }
    });
  }

  int _getDaysInMonth(int month, int year) {
    return DateTime(year, month + 1, 0).day;
  }

  void _calculateSalary() {
    final input = _salaryController.text.replaceAll(',', '').trim();
    if (input.isEmpty) {
      setState(() => results = {});
      return;
    }
    final salary = double.tryParse(input);
    if (salary == null) return;

    setState(() {
      fullSalary = salary;
      results = {};
      final currentYear = DateTime.now().year;
      int prevMonth = selectedSalaryMonth == 1 ? 12 : selectedSalaryMonth - 1;
      List<int> monthsToCalculate = [prevMonth, selectedSalaryMonth];

      for (var monthIdx in monthsToCalculate) {
        int daysInThatMonth = _getDaysInMonth(monthIdx, currentYear);
        results[monthIdx] = [];
        for (var lop = 0; lop <= maxLop; lop++) {
          double perDayRate = salary / daysInThatMonth;
          double netSalary = salary - (perDayRate * lop);
          results[monthIdx]!.add(netSalary);
        }
      }
    });
  }

  // ---- AGE LOGIC (UPDATED FOR DROPDOWNS) ----

  void _calculateAge() {
    // Validate if date exists (e.g. Feb 30)
    DateTime birthDate;
    try {
      birthDate = DateTime(selYear!, selMonth!, selDay!);
    } catch (e) {
      // If invalid date selected, default to last day of month
      birthDate = DateTime(selYear!, selMonth! + 1, 0);
    }

    DateTime now = DateTime.now();
    if (birthDate.isAfter(now)) return;

    int years = now.year - birthDate.year;
    int months = now.month - birthDate.month;
    int days = now.day - birthDate.day;

    if (days < 0) {
      months -= 1;
      days += DateTime(now.year, now.month, 0).day;
    }
    if (months < 0) {
      years -= 1;
      months += 12;
    }

    final diff = now.difference(birthDate);
    setState(() {
      _ageYears = years;
      _ageMonths = months;
      _ageDays = days;
      _totalMonths = (years * 12) + months;
      _totalWeeks = diff.inDays ~/ 7;
      _totalDays = diff.inDays;
      _totalHours = diff.inHours;
    });
  }

  // ---- PERSISTENCE ----

  Future<void> _loadSavedSalary() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_salaryPrefKey);
    if (saved != null) {
      setState(() => _salaryController.text = saved);
      _calculateSalary();
    }
  }

  Future<void> _saveSalary() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_salaryPrefKey, _salaryController.text);
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Salary saved!'), behavior: SnackBarBehavior.floating)
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Salary & Age Tools', style: TextStyle(color: Colors.white)),
          centerTitle: true,
          backgroundColor: Colors.indigo.shade900,
          bottom: const TabBar(
            indicatorColor: Colors.amber,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            tabs: [
              Tab(icon: Icon(Icons.account_balance_wallet_outlined, color: Colors.white), text: 'Salary'),
              Tab(icon: Icon(Icons.cake_outlined, color: Colors.white), text: 'Age/DOB'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _buildSalaryTab(),
            _buildAgeTab(),
          ],
        ),
      ),
    );
  }

  Widget _buildSalaryTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _salaryController,
            keyboardType: TextInputType.number,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            decoration: InputDecoration(
              labelText: 'Gross Monthly Salary',
              prefixIcon: const Icon(Icons.currency_rupee, color: Colors.green),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(15)),
              suffixIcon: IconButton(
                icon: const Icon(Icons.save_outlined, color: Colors.indigo),
                onPressed: _saveSalary,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<int>(
                  value: selectedSalaryMonth,
                  items: monthsMap.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(),
                  onChanged: (val) => setState(() => selectedSalaryMonth = val!),
                  decoration: const InputDecoration(labelText: 'Month', border: OutlineInputBorder()),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<int>(
                  value: maxLop,
                  items: maxLopOptions.map((e) => DropdownMenuItem(value: e, child: Text('$e Days'))).toList(),
                  onChanged: (val) => setState(() => maxLop = val!),
                  decoration: const InputDecoration(labelText: 'Max LOP', border: OutlineInputBorder()),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: _calculateSalary,
            icon: const Icon(Icons.calculate, color: Colors.white),
            label: const Text('CALCULATE', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.indigo,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
          const SizedBox(height: 20),
          if (results.isNotEmpty)
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: Colors.grey.shade300),
                borderRadius: BorderRadius.circular(10),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingRowColor: MaterialStateProperty.all(Colors.indigo.shade50),
                  columns: [
                    const DataColumn(label: Text('LOP Days', style: TextStyle(fontWeight: FontWeight.bold))),
                    ...results.keys.map((m) => DataColumn(
                        label: Text('${monthsMap[m]}', style: const TextStyle(fontWeight: FontWeight.bold))
                    )),
                  ],
                  rows: List.generate(maxLop + 1, (index) {
                    return DataRow(
                      cells: [
                        DataCell(Text('$index', style: const TextStyle(fontWeight: FontWeight.bold))),
                        ...results.keys.map((m) => DataCell(Text(currencyFormat.format(results[m]![index])))),
                      ],
                    );
                  }),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildAgeTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        children: [
          const Text("Select Date of Birth", style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          Row(
            children: [
              // DAY DROPDOWN
              Expanded(
                child: DropdownButtonFormField<int>(
                  value: selDay,
                  decoration: const InputDecoration(labelText: "Day", border: OutlineInputBorder()),
                  items: daysList.map((d) => DropdownMenuItem(value: d, child: Text(d.toString()))).toList(),
                  onChanged: (val) { selDay = val; _calculateAge(); },
                ),
              ),
              const SizedBox(width: 8),
              // MONTH DROPDOWN
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<int>(
                  value: selMonth,
                  decoration: const InputDecoration(labelText: "Month", border: OutlineInputBorder()),
                  items: monthsMap.entries.map((m) => DropdownMenuItem(value: m.key, child: Text(m.value))).toList(),
                  onChanged: (val) { selMonth = val; _calculateAge(); },
                ),
              ),
              const SizedBox(width: 8),
              // YEAR DROPDOWN
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<int>(
                  value: selYear,
                  decoration: const InputDecoration(labelText: "Year", border: OutlineInputBorder()),
                  items: yearsList.map((y) => DropdownMenuItem(value: y, child: Text(y.toString()))).toList(),
                  onChanged: (val) { selYear = val; _calculateAge(); },
                ),
              ),
            ],
          ),
          const SizedBox(height: 30),
          if (_ageYears != null) ...[
            Container(
              padding: const EdgeInsets.all(20),
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.indigo.shade900,
                borderRadius: BorderRadius.circular(15),
              ),
              child: Column(
                children: [
                  const Text("CURRENT AGE", style: TextStyle(color: Colors.white70)),
                  const SizedBox(height: 10),
                  Text(
                    "$_ageYears Years\n$_ageMonths Months | $_ageDays Days",
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: Colors.white),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            _ageStatTile("Total Months", "$_totalMonths"),
            _ageStatTile("Total Weeks", "$_totalWeeks"),
            _ageStatTile("Total Days", "$_totalDays"),
            _ageStatTile("Total Hours", "$_totalHours"),
          ],
        ],
      ),
    );
  }

  Widget _ageStatTile(String label, String value) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 5),
      child: ListTile(
        title: Text(label),
        trailing: Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
      ),
    );
  }
}