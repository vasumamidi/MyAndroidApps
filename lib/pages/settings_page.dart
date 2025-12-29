// import 'package:flutter/material.dart';
// import 'package:shared_preferences/shared_preferences.dart';
//
// class SettingsPage extends StatefulWidget {
//   const SettingsPage({Key? key}) : super(key: key);
//
//   @override
//   State<SettingsPage> createState() => _SettingsPageState();
// }
//
// class _SettingsPageState extends State<SettingsPage> {
//   final List<String> _fontSizeLabels = [
//     "Extra Small",
//     "Small",
//     "Medium",
//     "Large",
//     "Extra Large"
//   ];
//   final List<int> _fontSizes = [12, 14, 17, 20, 24];
//
//   int _currentFontSizeIndex = 2;
//   bool _cursorAtEnd = true;
//   bool _themeModeLight = false;
//   bool _editorThemeLight = false;
//
//   @override
//   void initState() {
//     super.initState();
//     _loadSettings();
//   }
//
//   Future _loadSettings() async {
//     final prefs = await SharedPreferences.getInstance();
//     setState(() {
//       _currentFontSizeIndex = prefs.getInt('fontSizeIndex') ?? 2;
//       _cursorAtEnd = prefs.getBool('cursorAtEnd') ?? true;
//       _themeModeLight = prefs.getBool('themeModeLight') ?? false;
//       _editorThemeLight = prefs.getBool('editorThemeLight') ?? false;
//     });
//   }
//
//   Future _cycleFontSize() async {
//     setState(() {
//       _currentFontSizeIndex = (_currentFontSizeIndex + 1) % _fontSizes.length;
//     });
//     final prefs = await SharedPreferences.getInstance();
//     await prefs.setInt('fontSizeIndex', _currentFontSizeIndex);
//   }
//
//   Future _setCursorAtEnd(bool value) async {
//     setState(() {
//       _cursorAtEnd = value;
//     });
//     final prefs = await SharedPreferences.getInstance();
//     await prefs.setBool('cursorAtEnd', value);
//   }
//
//   Future _setThemeModeLight(bool value) async {
//     setState(() {
//       _themeModeLight = value;
//     });
//     final prefs = await SharedPreferences.getInstance();
//     await prefs.setBool('themeModeLight', value);
//   }
//
//   Future _setEditorThemeLight(bool value) async {
//     setState(() {
//       _editorThemeLight = value;
//     });
//     final prefs = await SharedPreferences.getInstance();
//     await prefs.setBool('editorThemeLight', value);
//   }
//
//   @override
//   Widget build(BuildContext context) {
//     return Scaffold(
//       appBar: AppBar(
//         title: const Text("Settings"),
//         backgroundColor: const Color(0xFFB71C1C),
//         leading: IconButton(
//           icon: const Icon(Icons.arrow_back),
//           onPressed: () => Navigator.pop(context),
//           tooltip: 'Back',
//         ),
//       ),
//       body: ListView(
//         padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 20),
//         children: [
//           Row(
//             mainAxisAlignment: MainAxisAlignment.spaceBetween,
//             children: [
//               Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
//                 const Text(
//                   'Font Size',
//                   style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
//                 ),
//                 Text(
//                   _fontSizeLabels[_currentFontSizeIndex],
//                   style: TextStyle(color: Colors.grey[700], fontSize: 14),
//                 ),
//               ]),
//               IconButton(
//                 icon: const Icon(
//                   Icons.format_size,
//                   size: 32,
//                   color: Color(0xFFD32F2F),
//                 ),
//                 onPressed: _cycleFontSize,
//                 tooltip: 'Change Font Size',
//               ),
//             ],
//           ),
//           Card(
//             margin: const EdgeInsets.only(top: 12, bottom: 24),
//             elevation: 2,
//             child: Padding(
//               padding: const EdgeInsets.all(12.0),
//               child: Text(
//                 'The quick brown fox jumps over the lazy dog.',
//                 style: TextStyle(
//                   fontSize: _fontSizes[_currentFontSizeIndex].toDouble(),
//                   fontWeight: FontWeight.w400,
//                   color: Colors.black87,
//                 ),
//               ),
//             ),
//           ),
//           ListTile(
//             title: const Text('Cursor Position'),
//             subtitle: const Text('End of Text'),
//             trailing: Switch(
//               value: _cursorAtEnd,
//               onChanged: _setCursorAtEnd,
//               activeColor: const Color(0xFF512DA8), // Deep purple
//             ),
//           ),
//           const SizedBox(height: 12),
//           ListTile(
//             title: const Text('Global Theme'),
//             subtitle: const Text('Red'),
//             trailing: const CircleAvatar(
//               radius: 14,
//               backgroundColor: Color(0xFFD32F2F),
//             ),
//           ),
//           const SizedBox(height: 12),
//           ListTile(
//             title: const Text('Theme Mode'),
//             subtitle: Text(_themeModeLight ? 'Light' : 'Dark'),
//             trailing: Switch(
//               value: _themeModeLight,
//               onChanged: _setThemeModeLight,
//             ),
//           ),
//           const SizedBox(height: 12),
//           ListTile(
//             title: const Text('Editor Theme'),
//             subtitle: Text(_editorThemeLight ? 'Light' : 'Dark'),
//             trailing: Switch(
//               value: _editorThemeLight,
//               onChanged: _setEditorThemeLight,
//             ),
//           ),
//           const SizedBox(height: 12),
//           ListTile(
//             title: const Text('Storage Location'),
//             subtitle: const Text('/storage/emulated/0/Download/fastnote - Copy'),
//             trailing: IconButton(
//               icon: const Icon(Icons.folder_outlined, color: Color(0xFFD32F2F)),
//               onPressed: () {
//                 // No action implemented yet
//               },
//             ),
//           ),
//         ],
//       ),
//     );
//   }
// }
