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
  final NumberFormat formatter = NumberFormat.decimalPattern();

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue,
      TextEditingValue newValue,
      ) {
    String filtered = newValue.text.replaceAll(RegExp('[^0-9.]'), '');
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

class _AddExpensePageState extends State<AddExpensePage> {
  late final TextEditingController _nameController;
  late final TextEditingController _amountController;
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
  );


  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController();
    _amountController = TextEditingController();
    _newCategoryController = TextEditingController();
    _loadData();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _amountController.dispose();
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

        final fetchedCategories = expenses.map((e) => e['category'] ?? '').toSet();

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
      Fluttertoast.showToast(msg: "Expenses saved successfully");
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
    final amountText = _amountController.text.trim();

    if (name.isEmpty || amountText.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please fill all fields')),
      );
      return;
    }

    final amountCleaned = amountText.replaceAll(',', '');
    final amount = double.tryParse(amountCleaned);

    if (amount == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invalid amount')),
      );
      return;
    }

    final expense = {
      'name': name,
      'amount': amount,
      'type': isCashIn ? 'Cash In' : 'Cash Out',
      'category': selectedCategory ?? 'Default',
      'date': (_selectedDate ?? DateTime.now()).toIso8601String(),
      'ignore': isNA,
    };

    if (editingIndex != null) {
      expenses[editingIndex!] = expense;
      editingIndex = null;
      Fluttertoast.showToast(msg: "Expense updated");
    } else {
      expenses.add(expense);
      Fluttertoast.showToast(msg: "Expense added");
    }

    _resetFields();
    isNA = false;

    _saveExpenses();
    _sortExpenses();
    setState(() {});
  }


  void _resetFields() {
    _nameController.clear();
    _amountController.clear();
    _selectedDate = null;
    setState(() {
      isCashIn = true;
      editingIndex = null;
      isNA = false;
    });
  }

  void _editExpense(int index, Map item) {
    final originalIndex = expenses.indexOf(item as Map<String, dynamic>);
    final exp = expenses[originalIndex];
    _nameController.text = exp['name'] ?? '';
    var amt = exp['amount'];
    _amountController.text = amt?.toString() ?? '';
    isCashIn = (exp['type'] ?? '') == 'Cash In';
    selectedCategory = exp['category'] ?? 'Default';
    _selectedDate = DateTime.tryParse(exp['date'] ?? '');
    isNA = exp['ignore'] ?? false; // 👈 Load NA state
    editingIndex = originalIndex;
    setState(() {});
  }

  Map<String, double> _calculateTotals() {
    double inAmt = 0;
    double outAmt = 0;

    for (var exp in expenses) {
      if (exp['category'] != selectedCategory) continue;
      if (exp['ignore'] == true) continue; // 👈 NA items don't add or sub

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


  // --- CATEGORY ACTIONS ---

  void _showCategorySelectionDialog() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) {
        return ListView.builder(
          padding: const EdgeInsets.symmetric(vertical: 10),
          itemCount: categories.length,
          itemBuilder: (context, index) {
            final cat = categories[index];
            return ListTile(
              leading: Icon(Icons.label, color: cat == selectedCategory ? Colors.indigo : Colors.grey),
              title: Text(cat, style: TextStyle(fontWeight: FontWeight.bold, color: cat == selectedCategory ? Colors.indigo : null)),
              selected: cat == selectedCategory,
              onTap: () {
                setState(() {
                  selectedCategory = cat;
                  _resetFields();
                });
                Navigator.pop(context);
                SharedPreferences.getInstance().then((prefs) => prefs.setString('selectedCategory', cat));
              },
              onLongPress: () {
                Navigator.pop(context);
                _showCategoryContextMenu(cat);
              },
            );
          },
        );
      },
    );
  }

  void _showCategoryContextMenu(String category) {
    showModalBottomSheet(
      context: context,
      builder: (context) {
        return SafeArea(
          child: Wrap(
            children: [
              ListTile(leading: const Icon(Icons.edit), title: const Text('Edit'), onTap: () { Navigator.pop(context); _editCategory(category); }),
              ListTile(leading: const Icon(Icons.delete, color: Colors.red), title: const Text('Delete'), onTap: () { Navigator.pop(context); _deleteCategory(category); }),
            ],
          ),
        );
      },
    );
  }

  void _addCategory() {
    _newCategoryController.clear();
    showDialog(context: context, builder: (ctx) => AlertDialog(
      title: const Text('New Category'),
      content: TextField(controller: _newCategoryController, autofocus: true, decoration: const InputDecoration(hintText: 'Name')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        TextButton(onPressed: () {
          final newCat = _newCategoryController.text.trim();
          if (newCat.isNotEmpty && !categories.contains(newCat)) {
            setState(() { categories.add(newCat); selectedCategory = newCat; });
            _saveCategories();
          }
          Navigator.pop(ctx);
        }, child: const Text('Add')),
      ],
    ));
  }

  void _editCategory(String oldCategory) {
    _newCategoryController.text = oldCategory;
    showDialog(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Edit Category'),
      content: TextField(controller: _newCategoryController, autofocus: true),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        TextButton(onPressed: () {
          final newCat = _newCategoryController.text.trim();
          if (newCat.isNotEmpty) {
            setState(() {
              final idx = categories.indexOf(oldCategory);
              categories[idx] = newCat;
              if (selectedCategory == oldCategory) selectedCategory = newCat;
              for (var exp in expenses) { if (exp['category'] == oldCategory) exp['category'] = newCat; }
            });
            _saveCategories();
            _saveExpenses();
          }
          Navigator.pop(ctx);
        }, child: const Text('Save')),
      ],
    ));
  }

  void _deleteCategory(String category) {
    showDialog(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Delete Category'),
      content: Text('Delete "$category" and all its data?'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        TextButton(onPressed: () {
          setState(() {
            categories.remove(category);
            expenses.removeWhere((e) => e['category'] == category);
            if (selectedCategory == category) selectedCategory = 'Default';
          });
          _saveCategories();
          _saveExpenses();
          Navigator.pop(ctx);
        }, child: const Text('Delete', style: TextStyle(color: Colors.red))),
      ],
    ));
  }

  // --- CALC & DATE ---

  Future<void> _selectDate() async {
    final picked = await showDatePicker(context: context, initialDate: _selectedDate ?? DateTime.now(), firstDate: DateTime(2000), lastDate: DateTime.now());
    if (picked != null) setState(() => _selectedDate = picked);
  }

  void _showCalculator() {
    String input = '';
    String result = '';
    final formatter = NumberFormat.decimalPattern('en_IN');
    showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (context, setStateCalc) {
      void calc() {
        try {
          if (input.isEmpty) { setStateCalc(() => result = ''); return; }
          var eval = _evaluateExpression(input.replaceAll(',', ''));
          setStateCalc(() => result = eval != null ? formatter.format(eval) : 'Error');
        } catch (_) { setStateCalc(() => result = 'Error'); }
      }
      void press(String btn) {
        setStateCalc(() {
          if (btn == 'ce') input = '';
          else if (btn == '⌫') input = input.isNotEmpty ? input.substring(0, input.length - 1) : '';
          else if (btn == '=') { calc(); return; }
          else input += btn;
          calc();
        });
      }
      var buttons = ['ce','⌫','%','/','7','8','9','*','4','5','6','-','1','2','3','+','','0','.','='];
      return AlertDialog(
        title: const Text('Calculator'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(alignment: Alignment.centerRight, padding: const EdgeInsets.all(8), color: Colors.grey.shade200, child: Text(input.isEmpty ? '0' : input, style: const TextStyle(fontSize: 22))),
          const SizedBox(height: 5),
          Text(result, style: const TextStyle(fontSize: 18, color: Colors.blueGrey)),
          const SizedBox(height: 10),
          SizedBox(width: 260, child: GridView.builder(shrinkWrap: true, itemCount: buttons.length, gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, mainAxisSpacing: 4, crossAxisSpacing: 4), itemBuilder: (c, i) => buttons[i].isEmpty ? const SizedBox() : ElevatedButton(onPressed: () => press(buttons[i]), child: Text(buttons[i])))),
        ]),
        actions: [
          TextButton(onPressed: () { if (result.isNotEmpty && result != 'Error') { Clipboard.setData(ClipboardData(text: result)); Fluttertoast.showToast(msg: 'Copied'); } }, child: const Text('Copy')),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      );
    }));
  }

  double? _evaluateExpression(String expr) {
    try {
      expr = expr.replaceAllMapped(RegExp(r'(\d+)%'), (m) => (double.parse(m[1]!) / 100).toString());
      final parser = Parser();
      final exp = parser.parse(expr);
      return exp.evaluate(EvaluationType.REAL, ContextModel());
    } catch (e) { return null; }
  }

  // --- UI BUILDING ---

  @override
  Widget build(BuildContext context) {
    var filtered = selectedCategory == null ? [] : expenses.where((exp) {
      if (selectedCategory == 'Default' && (exp['name']?.toLowerCase() ?? '') == 'dummy') return false;
      return exp['category'] == selectedCategory;
    }).toList();

    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: _buildAppBar(filtered),
      body: Column(
        children: [
          _buildSummaryHeader(),
          _buildQuickAddCard(),
          Expanded(child: _buildTransactionList(filtered)),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(List filtered) {
    return AppBar(
      title: const Text('Finance Tracker', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
      backgroundColor: Colors.indigo[800],
      foregroundColor: Colors.white,
      elevation: 0,
        actions: [
          if (selectionMode) ...[
            IconButton(
              icon: const Icon(Icons.select_all),
              onPressed: () => setState(() =>
              selectedIndexes = Set.from(List.generate(filtered.length, (i) => i))),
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
          ] else ...[
            // 🧹 RESET / CLEAR ENTRY
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: "Clear entry",
              onPressed: _resetFields,
            ),

            IconButton(
              icon: const Icon(Icons.copy_all),
              onPressed: _copyToClipboard,
            ),

          ]
        ],
    );
  }

  Widget _buildSummaryHeader() {
    var totals = _calculateTotals();
    final balance = totals['balance']!;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.indigo[800],
        borderRadius: const BorderRadius.only(
          bottomLeft: Radius.circular(30),
          bottomRight: Radius.circular(30),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _summaryColumn("In", totals['in']!, Colors.greenAccent.shade400),
          _summaryColumn("Out", totals['out']!, Colors.redAccent.shade400),
          _summaryColumn(
            "Balance",
            balance,
            balance > 0
                ? Colors.greenAccent.shade400
                : balance < 0
                ? Colors.redAccent.shade400
                : Colors.grey.shade300,
          ),
        ],
      ),
    );
  }


  Widget _summaryColumn(String label, double amount, Color color) {
    return Column(
      children: [
        Text(
          label,
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 20,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          currencyFormatter.format(amount),
          style: TextStyle(
            color: color,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
      ],
    );
  }


  Widget _buildQuickAddCard() {
    return Card(
      margin: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: _showCategorySelectionDialog,
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey[300]!),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            selectedCategory ?? "Category",
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          const Icon(Icons.arrow_drop_down),
                        ],
                      ),
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.add_circle, color: Colors.indigo),
                  onPressed: _addCategory,
                ),
              ],
            ),

            const SizedBox(height: 12),

            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _nameController,
                    focusNode: _nameFocus,
                    textInputAction: TextInputAction.next,
                    onSubmitted: (_) =>
                        FocusScope.of(context).requestFocus(_amountFocus),
                    decoration: const InputDecoration(
                      labelText: "Description",
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.edit),
                    ),
                  ),
                ),

                const SizedBox(width: 8),

                IconButton(
                  icon: const Icon(Icons.add_circle, color: Colors.indigo),
                  tooltip: "New Expense",
                  onPressed: () {
                    _resetFields();
                    FocusScope.of(context).requestFocus(_nameFocus);
                  },
                ),
              ],
            ),


            const SizedBox(height: 12),

            Row(
              children: [
                SizedBox(
                  width: 190,
                  child: TextField(
                    controller: _amountController,
                    focusNode: _amountFocus,
                    keyboardType: TextInputType.number,
                    inputFormatters: [ThousandsSeparatorFormatter()],
                    decoration: const InputDecoration(
                      labelText: "Amount",
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.currency_rupee),
                    ),
                  ),
                ),

                const SizedBox(width: 10),

                _buildToggle(),
              ],
            ),

            const SizedBox(height: 12),

            SizedBox(
              width: double.infinity,
              height: 45,
              child: ElevatedButton(
                onPressed: _saveExpense,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.indigo[700],
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: Text(
                  editingIndex != null ? "Update Entry" : "Save Entry",
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }


  Widget _buildToggle() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // IN / OUT
        ToggleButtons(
          // 👈 If isNA is selected, deselect IN/OUT
          isSelected: isNA ? [false, false] : [isCashIn, !isCashIn],
          onPressed: (i) {
            setState(() {
              isNA = false; // 👈 Clicking IN/OUT turns off NA
              isCashIn = (i == 0);
            });
          },
          borderRadius: BorderRadius.circular(8),
          selectedColor: Colors.white,
          fillColor: isCashIn ? Colors.green : Colors.red,
          constraints: const BoxConstraints(minWidth: 50, minHeight: 45),
          children: const [
            Text("IN"),
            Text("OUT"),
          ],
        ),

        const SizedBox(width: 8),

        // ✅ NA (independent button)
        GestureDetector(
          onTap: () => setState(() => isNA = !isNA),
          child: Container(
            height: 45,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: isNA ? Colors.grey.shade400 : Colors.grey.shade200,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.grey.shade400),
            ),
            child: Row(
              children: [
                Icon(
                  isNA
                      ? Icons.check_box
                      : Icons.check_box_outline_blank,
                  size: 16,
                  color: Colors.grey.shade800,
                ),
                const SizedBox(width: 4),
                Text(
                  "NA",
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: Colors.grey.shade800,
                  ),
                ),
              ],
            ),
          ),
        ),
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
        final isIgnored = item['ignore'] == true; // 👈 check if NA
        final isSelected = selectedIndexes.contains(index);

        return Card(
          elevation: 0,
          color: isSelected ? Colors.indigo[50] : Colors.white,
          margin: const EdgeInsets.only(bottom: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: isSelected ? Colors.indigo : Colors.grey[200]!)),
          child: ListTile(
            onLongPress: () => setState(() { selectionMode = true; selectedIndexes.add(index); }),
            onTap: selectionMode
                ? () => setState(() => selectedIndexes.contains(index) ? selectedIndexes.remove(index) : selectedIndexes.add(index))
                : () => _editExpense(index, item),
            leading: CircleAvatar(
              // 👈 gray if NA
              backgroundColor: isIgnored ? Colors.grey[200] : (isOut ? Colors.red[50] : Colors.green[50]),
              child: Icon(isIgnored ? Icons.block : (isOut ? Icons.arrow_downward : Icons.arrow_upward), color: isIgnored ? Colors.red : (isOut ? Colors.red : Colors.green), size: 18),
            ),
            title: Text(
                item['name'],
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: isIgnored ? Colors.grey : Colors.black, // 👈 gray text if NA
                )
            ),
            subtitle: Text(DateFormat('dd MMM').format(DateTime.parse(item['date']))),
            trailing: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  currencyFormatter.format(item['amount']),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    // 👈 gray amount if NA
                    color: isIgnored ? Colors.grey : (isOut ? Colors.red[700] : Colors.green[700]),
                  ),
                ),
                if (isIgnored)
                  const Text(
                    "NA",
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.grey,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _deleteSelected(List filtered) {
    showDialog(context: context, builder: (ctx) => AlertDialog(
      title: const Text("Delete"),
      content: Text("Delete ${selectedIndexes.length} items?"),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
        TextButton(onPressed: () {
          setState(() {
            var itemsToDelete = selectedIndexes.map((i) => filtered[i]).toList();
            for (var item in itemsToDelete) { expenses.remove(item); }
            selectedIndexes.clear();
            selectionMode = false;
          });
          _saveExpenses();
          Navigator.pop(ctx);
        }, child: const Text("Delete", style: TextStyle(color: Colors.red))),
      ],
    ));
  }

  void _copyToClipboard() {
    if (selectedCategory == null) return;
    var catExpenses = expenses.where((e) => e['category'] == selectedCategory).toList();
    if (catExpenses.isEmpty) return;
    String text = catExpenses.map((e) => "${e['name']} - ${currencyFormatter.format(e['amount'])}").join("\n");
    Clipboard.setData(ClipboardData(text: text));
    Fluttertoast.showToast(msg: 'Category data copied');
  }
}