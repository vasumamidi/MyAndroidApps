import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class CategoryPage extends StatefulWidget {
  const CategoryPage({Key? key}) : super(key: key);

  @override
  State<CategoryPage> createState() => _CategoryPageState();
}

class _CategoryPageState extends State<CategoryPage> {
  List<String> categories = [];
  String selectedCategory = 'Default';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    categories = prefs.getStringList('categories') ?? ['Default'];
    selectedCategory = prefs.getString('selectedCategory') ?? 'Default';
    setState(() {});
  }

  Future<void> _selectCategory(String cat) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('selectedCategory', cat);
    setState(() => selectedCategory = cat);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Categories')),
      body: ListView.builder(
        itemCount: categories.length,
        itemBuilder: (_, i) {
          final cat = categories[i];
          return ListTile(
            title: Text(cat),
            trailing: cat == selectedCategory
                ? const Icon(Icons.check, color: Colors.green)
                : null,
            onTap: () => _selectCategory(cat),
          );
        },
      ),
    );
  }
}
