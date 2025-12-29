import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:intl/intl.dart';
import 'package:saf_stream/saf_stream.dart';
import 'package:saf_util/saf_util.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:math_expressions/math_expressions.dart';

class AddExpensePage extends StatefulWidget {
  final String folderUri;

  const AddExpensePage({Key? key, required this.folderUri}) : super(key: key);

  @override
  State<AddExpensePage> createState() => _AddExpensePageState();
}

class ThousandsSeparatorFormatter extends TextInputFormatter {
  final NumberFormat formatter = NumberFormat.decimalPattern('en_IN');

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue,
      TextEditingValue newValue,
      ) {
    String filtered = newValue.text.replaceAll(RegExp('[^0-9]'), '');
    if (filtered.isEmpty) return newValue.copyWith(text: '');
    double? value = double.tryParse(filtered);
    if (value == null) return oldValue;
    String formatted = formatter.format(value);
    int selectionIndex =
        formatted.length - (newValue.text.length - newValue.selection.end);
    selectionIndex = selectionIndex.clamp(0, formatted.length);
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: selectionIndex),
    );
  }
}

class _AddExpensePageState extends State<AddExpensePage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  late final TextEditingController _nameController;
  late final TextEditingController _amountController;
  late final TextEditingController _noteController;
  late final TextEditingController _newCategoryController;
  bool isNA = false;

  final FocusNode _nameFocus = FocusNode();
  final FocusNode _amountFocus = FocusNode();

  final SafUtil _saf = SafUtil();
  final SafStream _safStream = SafStream();

  bool selectionMode = false;
  Set<int> selectedIndexes = {};

  bool isCashIn = true;
  int? editingIndex;
  DateTime? _selectedDate;

  List<String> categories = [];
  List<Map<String, dynamic>> expenses = [];

  String? selectedCategory;

  final NumberFormat currencyFormatter = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹ ',
    decimalDigits: 0,
  );

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      setState(() {});
    });
    _nameController = TextEditingController();
    _amountController = TextEditingController();
    _noteController = TextEditingController();
    _newCategoryController = TextEditingController();
    _loadData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _nameController.dispose();
    _amountController.dispose();
    _noteController.dispose();
    _newCategoryController.dispose();
    _nameFocus.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  // --- DATA LOGIC ---

  Future<void> _loadData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      categories = prefs.getStringList('categories') ?? [];
      if (!categories.contains('Default')) categories.insert(0, 'Default');
      selectedCategory = prefs.getString('selectedCategory') ?? 'Default';

      final files = await _saf.list(widget.folderUri);
      dynamic jsonFile;
      try {
        jsonFile = files.firstWhere(
              (file) => (file.name ?? '').toLowerCase() == 'expenses.json',
        );
      } catch (_) {
        jsonFile = null;
      }

      if (jsonFile != null) {
        final bytes = await _safStream.readFileBytes(jsonFile.uri);
        final content = utf8.decode(bytes);

        expenses = List<Map<String, dynamic>>.from(json.decode(content));
        _sortExpenses();

        final fetchedCategories =
        expenses.map((e) => e['category'] ?? '').toSet();

        for (var cat in fetchedCategories) {
          if (cat != '' && !categories.contains(cat)) categories.add(cat);
        }
        if (!categories.contains('Default')) categories.insert(0, 'Default');

        await prefs.setStringList('categories', categories);
      } else {
        expenses = [];
      }
      setState(() {});
    } catch (e) {
      expenses = [];
      Fluttertoast.showToast(msg: "Failed to load data: $e");
    }
  }

  void _sortExpenses() {
    expenses.sort((a, b) {
      DateTime dateA = DateTime.tryParse(a['date'] ?? '') ?? DateTime(0);
      DateTime dateB = DateTime.tryParse(b['date'] ?? '') ?? DateTime(0);
      return dateB.compareTo(dateA);
    });
  }

  Future<void> _saveExpenses() async {
    try {
      final bytes = utf8.encode(json.encode(expenses));
      await _safStream.writeFileBytes(
        widget.folderUri,
        'expenses.json',
        'application/json',
        Uint8List.fromList(bytes),
        overwrite: true,
      );
    } catch (e) {
      Fluttertoast.showToast(msg: "Error saving expenses: $e");
    }
  }

  Future<void> _saveCategories() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('categories', categories);
  }

  void _saveExpense() {
    final name = _nameController.text.trim();
    final note = _noteController.text.trim();
    final amountText = _amountController.text.trim();

    if (name.isEmpty || amountText.isEmpty) {
      Fluttertoast.showToast(msg: "Please fill all fields");
      return;
    }

    final amountCleaned = amountText.replaceAll(',', '');
    final amount = double.tryParse(amountCleaned);

    if (amount == null) {
      Fluttertoast.showToast(msg: "Invalid amount");
      return;
    }

    final expense = {
      'name': name,
      'note': note,
      'amount': amount,
      'type': isCashIn ? 'Cash In' : 'Cash Out',
      'category': selectedCategory ?? 'Default',
      'date': (_selectedDate ?? DateTime.now()).toIso8601String(),
      'ignore': isNA,
    };

    setState(() {
      if (editingIndex != null) {
        expenses[editingIndex!] = expense;
        editingIndex = null;
      } else {
        expenses.add(expense);
      }
      _resetFields();
      _saveExpenses();
      _sortExpenses();
    });
    Navigator.pop(context);
  }

  void _resetFields() {
    _nameController.clear();
    _amountController.clear();
    _noteController.clear();
    _selectedDate = null;
    isCashIn = true;
    editingIndex = null;
    isNA = false;
  }

  void _editExpense(int index, Map item) {
    final originalIndex = expenses.indexOf(item as Map<String, dynamic>);
    final exp = expenses[originalIndex];
    _nameController.text = exp['name'] ?? '';
    _noteController.text = exp['note'] ?? '';
    _amountController.text = exp['amount']?.toInt().toString() ?? '';
    isCashIn = (exp['type'] ?? '') == 'Cash In';
    selectedCategory = exp['category'] ?? 'Default';
    _selectedDate = DateTime.tryParse(exp['date'] ?? '');
    isNA = exp['ignore'] ?? false;
    editingIndex = originalIndex;
    _showAddExpenseDialog();
  }

  Map<String, double> _calculateTotals([String? category]) {
    double inAmt = 0;
    double outAmt = 0;
    String targetCat = category ?? selectedCategory ?? 'Default';

    for (var exp in expenses) {
      if (exp['category'] != targetCat) continue;
      if (exp['ignore'] == true) continue;

      if (exp['type'] == 'Cash In' && exp['amount'] != null) {
        inAmt += exp['amount'];
      }
      if (exp['type'] == 'Cash Out' && exp['amount'] != null) {
        outAmt += exp['amount'];
      }
    }

    return {
      'in': inAmt,
      'out': outAmt,
      'balance': inAmt - outAmt,
    };
  }

  void _showAddExpenseDialog() {
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          shape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
          title: Text(editingIndex != null ? "Edit Expense" : "Add Expense"),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: _nameController,
                  autofocus: true,
                  textInputAction: TextInputAction.next,
                  onSubmitted: (_) {
                    FocusScope.of(context).requestFocus(_amountFocus);
                  },
                  decoration: const InputDecoration(
                      labelText: "Description", prefixIcon: Icon(Icons.edit)),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _amountController,
                  focusNode: _amountFocus,
                  keyboardType: TextInputType.number,
                  inputFormatters: [ThousandsSeparatorFormatter()],
                  decoration: const InputDecoration(
                      labelText: "Amount",
                      prefixIcon: Icon(Icons.currency_rupee)),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _noteController,
                  decoration: const InputDecoration(
                      labelText: "Note (Optional)",
                      prefixIcon: Icon(Icons.notes),
                      hintText: "Add extra details..."),
                  maxLines: 2,
                  minLines: 1,
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    ToggleButtons(
                      isSelected: isNA ? [false, false] : [isCashIn, !isCashIn],
                      onPressed: (i) => setDialogState(() {
                        isNA = false;
                        isCashIn = (i == 0);
                      }),
                      borderRadius: BorderRadius.circular(8),
                      selectedColor: Colors.white,
                      fillColor: isCashIn ? Colors.green : Colors.red,
                      constraints:
                      const BoxConstraints(minWidth: 50, minHeight: 40),
                      children: const [Text("IN"), Text("OUT")],
                    ),
                    const SizedBox(width: 10),
                    FilterChip(
                      label: const Text("NA"),
                      selected: isNA,
                      onSelected: (val) => setDialogState(() => isNA = val),
                    )
                  ],
                )
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () {
                  _resetFields();
                  Navigator.pop(context);
                },
                child: const Text("Cancel")),
            ElevatedButton(
              onPressed: _saveExpense,
              style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.indigo[800],
                  foregroundColor: Colors.white),
              child: const Text("Save"),
            ),
          ],
        ),
      ),
    );
  }

  // --- CATEGORY ACTIONS ---

  void _showCategoryContextMenu(String category) {
    showModalBottomSheet(
      context: context,
      builder: (context) {
        return SafeArea(
          child: Wrap(
            children: [
              ListTile(
                  leading: const Icon(Icons.edit),
                  title: const Text('Edit'),
                  onTap: () {
                    Navigator.pop(context);
                    _editCategory(category);
                  }),
              ListTile(
                  leading: const Icon(Icons.delete, color: Colors.red),
                  title: const Text('Delete'),
                  onTap: () {
                    Navigator.pop(context);
                    _deleteCategory(category);
                  }),
            ],
          ),
        );
      },
    );
  }

  void _addCategory() {
    _newCategoryController.clear();
    showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('New Category'),
          content: TextField(
              controller: _newCategoryController,
              autofocus: true,
              decoration: const InputDecoration(hintText: 'Name')),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            TextButton(
                onPressed: () {
                  final newCat = _newCategoryController.text.trim();
                  if (newCat.isNotEmpty && !categories.contains(newCat)) {
                    setState(() {
                      categories.add(newCat);
                      selectedCategory = newCat;
                    });
                    _saveCategories();
                  }
                  Navigator.pop(ctx);
                },
                child: const Text('Add')),
          ],
        ));
  }

  void _editCategory(String oldCategory) {
    _newCategoryController.text = oldCategory;
    showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Edit Category'),
          content: TextField(
              controller: _newCategoryController, autofocus: true),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            TextButton(
                onPressed: () {
                  final newCat = _newCategoryController.text.trim();
                  if (newCat.isNotEmpty) {
                    setState(() {
                      final idx = categories.indexOf(oldCategory);
                      categories[idx] = newCat;
                      if (selectedCategory == oldCategory)
                        selectedCategory = newCat;
                      for (var exp in expenses) {
                        if (exp['category'] == oldCategory)
                          exp['category'] = newCat;
                      }
                    });
                    _saveCategories();
                    _saveExpenses();
                  }
                  Navigator.pop(ctx);
                },
                child: const Text('Save')),
          ],
        ));
  }

  void _deleteCategory(String category) {
    showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Delete Category'),
          content: Text('Delete "$category" and all its data?'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            TextButton(
                onPressed: () {
                  setState(() {
                    categories.remove(category);
                    expenses.removeWhere((e) => e['category'] == category);
                    if (selectedCategory == category)
                      selectedCategory = 'Default';
                  });
                  _saveCategories();
                  _saveExpenses();
                  Navigator.pop(ctx);
                },
                child: const Text('Delete',
                    style: TextStyle(color: Colors.red))),
          ],
        ));
  }

  // --- CALC ---

  void _showCalculator() {
    String input = '';
    String result = '';
    final formatter = NumberFormat.decimalPattern('en_IN');
    showDialog(
        context: context,
        builder: (ctx) => StatefulBuilder(builder: (context, setStateCalc) {
          void calc() {
            try {
              if (input.isEmpty) {
                setStateCalc(() => result = '');
                return;
              }
              var eval = _evaluateExpression(input.replaceAll(',', ''));
              setStateCalc(() => result =
              eval != null ? formatter.format(eval) : 'Error');
            } catch (_) {
              setStateCalc(() => result = 'Error');
            }
          }

          void press(String btn) {
            setStateCalc(() {
              if (btn == 'ce')
                input = '';
              else if (btn == '⌫')
                input = input.isNotEmpty
                    ? input.substring(0, input.length - 1)
                    : '';
              else if (btn == '=') {
                calc();
                return;
              } else
                input += btn;
              calc();
            });
          }

          var buttons = [
            'ce', '⌫', '%', '/', '7', '8', '9', '*', '4', '5', '6', '-', '1', '2', '3', '+', '', '0', '.', '='
          ];
          return AlertDialog(
            title: const Text('Calculator'),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.all(8),
                  color: Colors.grey.shade200,
                  child: Text(input.isEmpty ? '0' : input,
                      style: const TextStyle(fontSize: 22))),
              const SizedBox(height: 5),
              Text(result,
                  style:
                  const TextStyle(fontSize: 18, color: Colors.blueGrey)),
              const SizedBox(height: 10),
              SizedBox(
                  width: 260,
                  child: GridView.builder(
                      shrinkWrap: true,
                      itemCount: buttons.length,
                      gridDelegate:
                      const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 4,
                          mainAxisSpacing: 4,
                          crossAxisSpacing: 4),
                      itemBuilder: (c, i) => buttons[i].isEmpty
                          ? const SizedBox()
                          : ElevatedButton(
                          onPressed: () => press(buttons[i]),
                          child: Text(buttons[i])))),
            ]),
            actions: [
              TextButton(
                  onPressed: () {
                    if (result.isNotEmpty && result != 'Error') {
                      Clipboard.setData(ClipboardData(text: result));
                      Fluttertoast.showToast(msg: 'Copied');
                    }
                  },
                  child: const Text('Copy')),
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close')),
            ],
          );
        }));
  }

  double? _evaluateExpression(String expr) {
    try {
      expr = expr.replaceAllMapped(
          RegExp(r'(\d+)%'), (m) => (double.parse(m[1]!) / 100).toString());
      final parser = Parser();
      final exp = parser.parse(expr);
      return exp.evaluate(EvaluationType.REAL, ContextModel());
    } catch (e) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    var filtered = selectedCategory == null
        ? []
        : expenses.where((exp) {
      if (selectedCategory == 'Default' &&
          (exp['name']?.toLowerCase() ?? '') == 'dummy') return false;
      return exp['category'] == selectedCategory;
    }).toList();

    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(
        title: const Text('Finance Tracker',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
        backgroundColor: Colors.indigo[800],
        foregroundColor: Colors.white,
        elevation: 0,
        actions: _buildAppBarActions(filtered),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          // TAB 1: Home
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSummaryHeader(),
              const Divider(
                  height: 1,
                  thickness: 1.5,
                  color: Colors.black26,
                  indent: 20,
                  endIndent: 20),
              GestureDetector(
                onTap: () => _tabController.animateTo(1),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.only(left: 20, top: 16, bottom: 8),
                  child: Text(
                    selectedCategory ?? 'Default',
                    style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 22,
                        color: Colors.indigo,
                        letterSpacing: 1.1),
                  ),
                ),
              ),
              Expanded(child: _buildTransactionList(filtered)),
            ],
          ),
          // TAB 2: Categories
          _buildCategoryManagerTab(),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed:
        _tabController.index == 0 ? _showAddExpenseDialog : _addCategory,
        backgroundColor: Colors.indigo[800],
        child: const Icon(Icons.add, color: Colors.white),
      ),
      bottomNavigationBar: Container(
        color: Colors.indigo[800],
        child: TabBar(
          controller: _tabController,
          indicatorColor: Colors.amber,
          indicatorWeight: 3,
          labelColor: Colors.amber,
          unselectedLabelColor: Colors.white60,
          labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
          tabs: const [
            Tab(icon: Icon(Icons.home), text: "Home"),
            Tab(icon: Icon(Icons.folder_copy), text: "Categories"),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildAppBarActions(List filtered) {
    if (selectionMode) {
      return [
        IconButton(
          icon: const Icon(Icons.select_all),
          onPressed: () => setState(() => selectedIndexes =
              Set.from(List.generate(filtered.length, (i) => i))),
        ),
        IconButton(
          icon: const Icon(Icons.delete),
          onPressed: () => _deleteSelected(filtered),
        ),
        IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => setState(() {
            selectionMode = false;
            selectedIndexes.clear();
          }),
        ),
      ];
    } else {
      return [
        IconButton(
            icon: const Icon(Icons.calculate_outlined),
            onPressed: _showCalculator),
        IconButton(
            icon: const Icon(Icons.close),
            tooltip: "Clear entry",
            onPressed: _resetFields),
        IconButton(icon: const Icon(Icons.copy_all), onPressed: _copyToClipboard),
      ];
    }
  }

  Widget _buildCategoryManagerTab() {
    double totalIn = 0;
    double totalOut = 0;
    for (var exp in expenses) {
      if (exp['ignore'] == true) continue;
      if (exp['type'] == 'Cash In') totalIn += exp['amount'];
      if (exp['type'] == 'Cash Out') totalOut += exp['amount'];
    }
    double grandBalance = totalIn - totalOut;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(left: 20, top: 16, bottom: 10),
          child: Text(
            "Manage Categories",
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.indigo),
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.only(left: 16, right: 16, bottom: 20),
            itemCount: categories.length,
            itemBuilder: (context, index) {
              final cat = categories[index];
              final catTotals = _calculateTotals(cat);
              final isSelected = cat == selectedCategory;
              final balance = catTotals['balance']!;

              return Card(
                elevation: isSelected ? 4 : 1,
                margin: const EdgeInsets.only(bottom: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: isSelected ? const BorderSide(color: Colors.indigo, width: 2) : BorderSide.none,
                ),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: isSelected ? Colors.indigo : Colors.grey[200],
                    child: Icon(Icons.folder, color: isSelected ? Colors.white : Colors.grey),
                  ),
                  title: Text(cat, style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text(
                    "Balance: ${currencyFormatter.format(balance)}",
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: balance > 0 ? Colors.green : (balance < 0 ? Colors.red : Colors.grey),
                    ),
                  ),
                  onTap: () {
                    setState(() {
                      selectedCategory = cat;
                      _tabController.animateTo(0);
                    });
                    SharedPreferences.getInstance().then((prefs) => prefs.setString('selectedCategory', cat));
                  },
                  onLongPress: () => _showCategoryContextMenu(cat),
                ),
              );
            },
          ),
        ),
        Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: Colors.white,
            boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 10, offset: Offset(0, -2))],
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.only(left: 20, right: 85, top: 12, bottom: 12),
              child: Row(
                children: [
                  const Icon(Icons.account_balance_wallet, color: Colors.indigo),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text("TOTAL BALANCE", style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.grey)),
                        Text(
                          currencyFormatter.format(grandBalance),
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 18,
                            color: grandBalance >= 0 ? Colors.green[700] : Colors.red[700],
                          ),
                        ),
                        Text(
                          "In: ${currencyFormatter.format(totalIn)}  |  Out: ${currencyFormatter.format(totalOut)}",
                          style: const TextStyle(fontSize: 14, color: Colors.black54),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSummaryHeader() {
    var totals = _calculateTotals();
    final balance = totals['balance']!;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: const BoxDecoration(
        color: Colors.white38,
        borderRadius: BorderRadius.only(
            bottomLeft: Radius.circular(30), bottomRight: Radius.circular(30)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _summaryColumn("In", totals['in']!, Colors.green),
          _summaryColumn("Out", totals['out']!, Colors.redAccent.shade400),
          _summaryColumn(
              "Balance",
              balance,
              balance > 0
                  ? Colors.green
                  : (balance < 0
                  ? Colors.redAccent.shade400
                  : Colors.grey.shade300)),
        ],
      ),
    );
  }

  Widget _summaryColumn(String label, double amount, Color color) {
    return Column(
      children: [
        Text(label,
            style: const TextStyle(
                color: Colors.black, fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        Text(currencyFormatter.format(amount),
            style: TextStyle(
                color: color, fontWeight: FontWeight.bold, fontSize: 18)),
      ],
    );
  }

  Widget _buildTransactionList(List filtered) {
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: filtered.length,
      itemBuilder: (context, index) {
        final item = filtered[index];
        final isOut = item['type'] == 'Cash Out';
        final isIgnored = item['ignore'] == true;
        final isSelected = selectedIndexes.contains(index);
        final note = item['note']?.toString() ?? '';

        return Card(
          elevation: 0,
          color: isSelected ? Colors.indigo[50] : Colors.white,
          margin: const EdgeInsets.only(bottom: 10),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                  color: isSelected ? Colors.indigo : Colors.grey[200]!)),
          child: ListTile(
            onLongPress: () => setState(() {
              selectionMode = true;
              selectedIndexes.add(index);
            }),
            onTap: selectionMode
                ? () => setState(() => selectedIndexes.contains(index)
                ? selectedIndexes.remove(index)
                : selectedIndexes.add(index))
                : () => _editExpense(index, item),
            leading: CircleAvatar(
              backgroundColor: isIgnored
                  ? Colors.grey[200]
                  : (isOut ? Colors.red[50] : Colors.green[50]),
              child: Icon(
                  isIgnored
                      ? Icons.block
                      : (isOut ? Icons.arrow_downward : Icons.arrow_upward),
                  color:
                  isIgnored ? Colors.red : (isOut ? Colors.red : Colors.green),
                  size: 18),
            ),
            title: Text(item['name'],
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: isIgnored ? Colors.grey : Colors.black)),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(DateFormat('dd MMM').format(DateTime.parse(item['date']))),
                if (note.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      note,
                      style: TextStyle(
                        fontSize: 12,
                        fontStyle: FontStyle.italic,
                        color: isIgnored ? Colors.grey : Colors.indigo[400],
                      ),
                    ),
                  ),
              ],
            ),
            trailing: Text(currencyFormatter.format(item['amount']),
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    color: isIgnored
                        ? Colors.grey
                        : (isOut ? Colors.red[700] : Colors.green))),
          ),
        );
      },
    );
  }

  void _deleteSelected(List filtered) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Delete"),
        content: Text("Delete ${selectedIndexes.length} items?"),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
          TextButton(
              onPressed: () {
                setState(() {
                  var itemsToDelete =
                  selectedIndexes.map((i) => filtered[i]).toList();
                  for (var item in itemsToDelete) {
                    expenses.remove(item);
                  }
                  selectedIndexes.clear();
                  selectionMode = false;
                });
                _saveExpenses();
                Navigator.pop(ctx);
              },
              child: const Text("Delete", style: TextStyle(color: Colors.red))),
        ],
      ),
    );
  }

  void _copyToClipboard() {
    if (selectedCategory == null) return;
    var catExpenses =
    expenses.where((e) => e['category'] == selectedCategory).toList();
    if (catExpenses.isEmpty) return;
    String text = catExpenses
        .map((e) =>
    "${e['name']}${e['note'] != null ? ' (${e['note']})' : ''} - ${currencyFormatter.format(e['amount'])}")
        .join("\n");
    Clipboard.setData(ClipboardData(text: text));
    Fluttertoast.showToast(msg: 'Category data copied');
  }
}