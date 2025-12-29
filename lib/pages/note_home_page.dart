import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:saf_util/saf_util.dart';
import 'package:saf_stream/saf_stream.dart';

import 'new_note_page.dart';
import '../widgets/folder_dropdown.dart';
import 'package:intl/intl.dart';
import '../widgets/app_drawer.dart';
import 'package:saf_util/saf_util_platform_interface.dart';
import 'trash_page.dart';
import '../utils/note_lock.dart'; // <- adjust path if your file is in another folder
import 'package:share_plus/share_plus.dart';
import '../screens/add_expense_page.dart';
import 'package:fluttertoast/fluttertoast.dart';
import '../screens/calendar_events.dart';
import '../screens/salary_calculator.dart';
import '../pages/trading_tracker_page.dart';

import 'package:flutter_markdown/flutter_markdown.dart';


class NoteHomePage extends StatefulWidget {
  final Function(Color) onThemeColorChanged;

  const NoteHomePage({super.key, required this.onThemeColorChanged});


  @override
  State<NoteHomePage> createState() => _NoteHomePageState();
}

enum SortMode { byName, byDate }

class _NoteHomePageState extends State<NoteHomePage> {
  final SafUtil _saf = SafUtil();
  final SafStream _safStream = SafStream();
  static const MethodChannel _channel =
  MethodChannel('safe_notepad/permissions');
  int _currentTabIndex = 0; // 0 = Home, 1 = Folders

  SortMode _sortMode = SortMode.byDate;
  double _fontSize = 17;

  String? _currentUri;
  String? _savedLastUri;

  final List<String> _navStack = [];
  late String _rootFolderUri; // store the dynamic root folder URI

  List<SafDocumentFile> _entries = [];
  List<SafDocumentFile> _folders = [];
  List<SafDocumentFile> _allFolders = [];
  Map<String, String> _noteContentsCache = {};

  String? _selectedFolder;

  final Set<String> _selectedUris = {};

  bool get _isSelectionMode => _selectedUris.isNotEmpty;

  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  bool _isSearching = false;
  final FocusNode _searchFocusNode = FocusNode();

  String? _selectedFolderName;
  bool _isTrashedName(String name) => name.startsWith('.trash__');
  Map<String, bool> _pinnedNotes = {};
  Map<String, bool> _lockedNotes = {};

  String _makeTrashName(String original) {
    final ts = DateTime.now().millisecondsSinceEpoch;
    return '.trash__${ts}__${original}';
  }

  @override
  void initState() {
    super.initState();

    // Start lightweight initializations immediately
    _loadFontSize();
    _loadPinnedNotes();
    _loadLockedNotes();

    // Defer heavy folder loading after first frame rendered
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _restoreFolderAndLoad();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  TextSpan highlightSearch(String text, String query) {
    if (query.isEmpty) return TextSpan(text: text);

    final lowerText = text.toLowerCase();
    final lowerQuery = query.toLowerCase();

    List<TextSpan> spans = [];
    int start = 0;
    int index;

    while ((index = lowerText.indexOf(lowerQuery, start)) != -1) {
      if (index > start) {
        spans.add(TextSpan(text: text.substring(start, index))); // normal text
      }
      spans.add(
        TextSpan(
          text: text.substring(index, index + query.length),
          style: TextStyle(
            backgroundColor: Colors.yellow, // highlight color
            fontWeight: FontWeight.bold,
          ),
        ),
      );
      start = index + query.length;
    }

    if (start < text.length) {
      spans.add(TextSpan(text: text.substring(start)));
    }

    return TextSpan(children: spans);
  }
  Future<void> _openFolderSmooth(String uri) async {
    if (_currentUri != null) _navStack.add(_currentUri!);

    setState(() {
      _currentUri = uri;
      _selectedFolder = uri;
      _entries = []; // 👈 clear old notes first (important for smoothness)
    });

    // small delay for animation feel
    await Future.delayed(const Duration(milliseconds: 120));

    await _list(); // load new folder notes

    if (mounted) setState(() {});
  }
  String _getPreviewText(String uri) {
    final content = _noteContentsCache[uri];
    if (content == null || content.isEmpty) return '';

    final lines = content.split('\n');
    final preview = lines.take(2).join(' ').trim();

    return preview.length > 120
        ? '${preview.substring(0, 120)}...'
        : preview;
  }

  Future _loadPinnedNotes() async {
    final prefs = await SharedPreferences.getInstance();
    final pinnedMap = prefs.getString('pinnedNotes');
    if (pinnedMap != null) {
      _pinnedNotes = Map<String, bool>.from(jsonDecode(pinnedMap));
    }
  }
  List<SafDocumentFile> _buildBreadcrumbPath() {
    if (_currentUri == null) return [];

    final List<SafDocumentFile> path = [];

    for (final uri in [..._navStack, _currentUri!]) {
      final folder = _allFolders.firstWhere(
            (f) => f.uri == uri,
        orElse: () => SafDocumentFile(
          uri: uri,
          name: 'Unknown',
          isDir: true,
          length: 0,
          lastModified: 0,
        ),
      );
      path.add(folder);
    }

    return path;
  }
  Widget _buildBreadcrumbs() {
    final path = _buildBreadcrumbPath();

    if (path.isEmpty) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        boxShadow: const [
          BoxShadow(
            color: Colors.black12,
            blurRadius: 2,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: List.generate(path.length, (index) {
            final folder = path[index];

            return Row(
              children: [
                InkWell(
                  onTap: () async {
                    _currentUri = folder.uri;
                    _selectedFolder = folder.uri;
                    _navStack.removeRange(index, _navStack.length);
                    await _list();
                    setState(() {});
                  },
                  child: Text(
                    folder.name,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Colors.indigo,
                    ),
                  ),
                ),
                if (index != path.length - 1)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6),
                    child: Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: Colors.grey,
                    ),
                  ),
              ],
            );
          }),
        ),
      ),
    );
  }

  Future<void> _createFolder() async {
    if (_savedLastUri == null) {
      Fluttertoast.showToast(msg: "Pick a folder first");
      return;
    }

    String folderName = '';
    final TextEditingController controller = TextEditingController();

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Create Folder'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Folder name',
          ),
          onChanged: (value) => folderName = value.trim(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              if (folderName.isNotEmpty) {
                Navigator.pop(ctx, true);
              }
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );

    if (confirmed != true || folderName.isEmpty) return;

    try {
      await _channel.invokeMethod(
        'createFolder',
        {
          'parentUri': _savedLastUri, // ✅ ALWAYS ROOT
          'folderName': folderName,
        },
      );

      _allFolders = await _loadAllFoldersRecursively(_savedLastUri!);
      await _list();

      Fluttertoast.showToast(msg: "Folder created");
    } catch (e) {
      Fluttertoast.showToast(msg: "Failed to create folder");
    }
  }

  Future<void> _copyNoteContent(SafDocumentFile entry) async {
    try {
      String content;
      // Check if we have the content in cache; otherwise, read it
      if (_noteContentsCache.containsKey(entry.uri)) {
        content = _noteContentsCache[entry.uri]!;
      } else {
        final bytes = await _safStream.readFileBytes(entry.uri);
        content = utf8.decode(bytes);
      }

      if (content.isNotEmpty) {
        await Clipboard.setData(ClipboardData(text: content));
        Fluttertoast.showToast(msg: "Content copied to clipboard");
      } else {
        Fluttertoast.showToast(msg: "Note is empty");
      }
    } catch (e) {
      Fluttertoast.showToast(msg: "Failed to copy: $e");
    }
  }
  Future<void> _renameFolder(SafDocumentFile folder) async {
    String newName = '';
    final controller = TextEditingController(text: folder.name);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Folder'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Folder name',
          ),
          onChanged: (v) => newName = v.trim(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              if (newName.isNotEmpty) {
                Navigator.pop(ctx, true);
              }
            },
            child: const Text('Rename'),
          ),
        ],
      ),
    );

    if (confirmed != true || newName.isEmpty) return;

    try {
      await _channel.invokeMethod(
        'renameFolder',
        {
          'uri': folder.uri,
          'newName': newName,
        },
      );

      _allFolders = await _loadAllFoldersRecursively(
        _savedLastUri ?? _currentUri!,
      );

      await _list();

      if (mounted) setState(() {});

      Fluttertoast.showToast(msg: "Folder renamed");
    } catch (e) {
      Fluttertoast.showToast(msg: "Rename failed");
    }
  }
  Future<void> _deleteFolder(SafDocumentFile folder) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete Folder?'),
        content: const Text(
          'This will permanently delete the folder and all its contents.',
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

    if (confirmed != true) return;

    try {
      await _channel.invokeMethod(
        'deleteFolder',
        {
          'uri': folder.uri,
        },
      );

      // ✅ If deleted folder is currently open → go back to root
      if (_selectedFolder == folder.uri) {
        _selectedFolder = _savedLastUri;
        _currentUri = _savedLastUri;
        _selectedFolderName = null;
      }

      // ✅ Refresh ALL folders list (used by Folders tab)
      _allFolders = await _loadAllFoldersRecursively(
        _savedLastUri ?? _currentUri!,
      );

      // ✅ Refresh notes list
      await _list();

      if (mounted) setState(() {});

      Fluttertoast.showToast(msg: "Folder deleted");
    } catch (e) {
      Fluttertoast.showToast(msg: "Delete failed");
    }
  }



  Future<List<SafDocumentFile>> _loadAllFoldersRecursively(String uri) async {
    List<SafDocumentFile> allFolders = [];

    Future<void> _traverse(String currentUri) async {
      try {
        var files = await _saf.list(currentUri);
        var folders = files.where((f) => f.isDir).toList();

        // add folders avoiding duplicates
        folders = folders
            .where((f) => !allFolders.any((af) => af.uri == f.uri))
            .toList();
        allFolders.addAll(folders);

        // recursively traverse subfolders
        for (var folder in folders) {
          await _traverse(folder.uri);
        }
      } catch (e) {
        // handle errors or permissions issues silently
      }
    }

    await _traverse(uri);

    // ensure root folder itself is included at the top
    final rootFolder = SafDocumentFile(
      uri: uri,
      name: "Default", // friendly name for root
      isDir: true,
      length: 0,
      lastModified: 0,
    );

    if (!allFolders.any((f) => f.uri == rootFolder.uri)) {
      allFolders.insert(0, rootFolder);
    }

    return allFolders;
  }

  Future<Map<String, dynamic>?> _askUserLockOption(String uri) async {
    String pin = '';
    bool useFingerprint = false;
    final controller = TextEditingController();

    // Load stored fingerprint preference if any to prefill checkbox
    bool initialFingerprint = await NoteLock.getUseFingerprint(uri);

    useFingerprint = initialFingerprint;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setState) => AlertDialog(
            title: const Text('Set Lock'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: controller,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Enter PIN'),
                  onChanged: (val) => pin = val,
                ),
                FutureBuilder<bool>(
                  future: NoteLock.isBiometricAvailable(),
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.done &&
                        snapshot.hasData &&
                        snapshot.data == true) {
                      return CheckboxListTile(
                        value: useFingerprint,
                        onChanged: (val) {
                          setState(() {
                            useFingerprint = val ?? false;
                          });
                        },
                        title: const Text('Enable Fingerprint'),
                      );
                    } else {
                      return const SizedBox.shrink();
                    }
                  },
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () {
                  if (pin.isNotEmpty) Navigator.pop(ctx);
                },
                child: const Text('Save'),
              ),
            ],
          ),
        );
      },
    );

    if (pin.isEmpty) return null;
    return {'pin': pin, 'fingerprint': useFingerprint};
  }

  Future _loadLockedNotes() async {
    final prefs = await SharedPreferences.getInstance();
    final lockedMap = prefs.getString('lockedNotes');
    if (lockedMap != null) {
      _lockedNotes = Map<String, bool>.from(jsonDecode(lockedMap));
    }
  }

  Future<void> _deleteNote(SafDocumentFile entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Move note to Recycle Bin?'),
        content: const Text('You can restore it later from the Recycle Bin.'),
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

    if (confirmed != true) return;

    try {
      final trashedName = _makeTrashName(entry.name);
      await _saf.rename(entry.uri, false, trashedName);

      setState(() {
        _entries.removeWhere((e) => e.uri == entry.uri);
        _selectedUris.remove(entry.uri);
        _noteContentsCache.remove(entry.uri); // Clear cached content
      });

      // showTopMessage(context, 'moved to Trash');
      Fluttertoast.showToast(msg: "moved to Trash");
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Error deleting note: $e')));
    }
  }

  void _toggleLock(String uri) async {
    final prefs = await SharedPreferences.getInstance();

    if (_lockedNotes[uri] == true) {
      final currentPin = await NoteLock.getPin(uri);
      if (currentPin == null) return;

      bool verified = await _showPinDialog(currentPin);
      if (!verified) return; // do not unlock if PIN wrong

      await NoteLock.removePin(uri);
      await NoteLock.setUseFingerprint(uri, false);
      _lockedNotes[uri] = false;
    } else {
      final result = await _askUserLockOption(uri);
      if (result != null) {
        await NoteLock.setPin(uri, result['pin']);
        // Only set fingerprint if biometrics are available and checkbox enabled
        final bioAvailable = await NoteLock.isBiometricAvailable();
        final useFingerprint = bioAvailable && (result['fingerprint'] ?? false);
        await NoteLock.setUseFingerprint(uri, useFingerprint);
        _lockedNotes[uri] = true;
      }
    }

    await prefs.setString('lockedNotes', jsonEncode(_lockedNotes));
    setState(() {});
  }

  void _togglePin(String uri) async {
    setState(() {
      _pinnedNotes[uri] = !(_pinnedNotes[uri] ?? false);
    });

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('pinnedNotes', jsonEncode(_pinnedNotes));

    // Refresh the UI so the note jumps to the top immediately
    await _list();
  }

  Future _restoreFolderAndLoad() async {
    final prefs = await SharedPreferences.getInstance();
    final uri = prefs.getString('selectedFolderUri');
    if (uri != null && await _canAccessUri(uri)) {
      _currentUri = uri;
      _selectedFolder = uri;
      _savedLastUri = uri;

      // Start folder loading asynchronously without awaiting immediately
      _loadAllFoldersRecursively(uri).then((folders) {
        if (mounted) {
          setState(() {
            _allFolders = folders; // ✅ permanent list
          });
        }
      });


      // Continue with listing notes immediately
      await _list();

      if (mounted) setState(() {});
    } else {
      await prefs.remove('selectedFolderUri');
      _currentUri = null;
      _selectedFolder = null;
      _savedLastUri = null;
      if (mounted) setState(() {});
    }
  }


  void _showThemeColorDialog() {
    final colors = [
      Colors.indigo,
      Colors.red,
      Colors.green,
      Colors.blue,
      Colors.orange,
      Colors.purple,
    ];
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Select Theme Color'),
          content: SingleChildScrollView(
            child: Wrap(
              spacing: 12,
              children: colors.map((color) {
                return GestureDetector(
                  onTap: () {
                    widget.onThemeColorChanged(color);
                    Navigator.pop(context);
                  },
                  child: CircleAvatar(backgroundColor: color, radius: 20),
                );
              }).toList(),
            ),
          ),
        );
      },
    );
  }

  Future _openLastFolder() async {
    if (_savedLastUri != null) {
      _currentUri = _savedLastUri;
      _selectedFolder = _currentUri;
      await _list();
      if (mounted) setState(() {});
    }
  }

  Future _pickFolder() async {
    final dirFile = await _saf.pickDirectory(
      writePermission: true,
      persistablePermission: true,
    );
    if (dirFile == null) return;

    final uri = dirFile.uri;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('selectedFolderUri', uri);

    if (mounted) {
      setState(() {
        _folders.clear();
        _entries.clear();
        _currentUri = uri;
        _selectedFolder = uri;
      });
    }

    _folders = await _loadAllFoldersRecursively(uri);

    await _list();
    if (mounted) {
      setState(() {});
      Fluttertoast.showToast(msg: "Folder selected");
    }
  }

  Future _onFolderSelected(String uri) async {
    if (_currentUri != null) _navStack.add(_currentUri!);
    _currentUri = uri;
    _selectedFolder = uri;

    // ✅ FIX: Always resolve name from _allFolders
    final folder = _allFolders.firstWhere(
          (f) => f.uri == uri,
      orElse: () => SafDocumentFile(
        name: 'Unknown Folder', // fallback (never shows path)
        uri: uri,
        isDir: true,
        length: 0,
        lastModified: 0,
      ),
    );

    _selectedFolderName = folder.name;

    await _list();
    if (mounted) setState(() {});
  }


  void _showSearch() {
    showDialog(
      context: context,
      builder: (_) {
        return AlertDialog(
          title: const Text('Search Notes'),
          content: TextField(
            controller: _searchController,
            style: const TextStyle(fontSize: 14),
            decoration: InputDecoration(
              hintText: 'Search notes...',
              hintStyle: TextStyle(color: Colors.grey.shade500),
              prefixIcon: Icon(Icons.search, color: Colors.blue),
              suffixIcon: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: _searchQuery.isNotEmpty
                    ? IconButton(
                        key: const ValueKey('clear'),
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          setState(() {
                            _searchQuery = '';
                            _searchController.clear();
                          });
                          FocusScope.of(context).unfocus();
                        },
                      )
                    : const SizedBox(key: ValueKey('empty')),
              ),
              filled: true,
              fillColor: Colors.grey.shade100,
              contentPadding: const EdgeInsets.symmetric(
                vertical: 0,
                horizontal: 12,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
            onChanged: (value) {
              setState(() {
                _searchQuery = value.toLowerCase();
              });
            },
          ),
          actions: [
            TextButton(
              onPressed: () {
                _searchController.clear();
                setState(() => _searchQuery = '');
                Navigator.pop(context);
              },
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _resetNoteLock(String uri) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Reset Lock?'),
        content: const Text(
          'This will remove the PIN and unlock the note permanently. Are you sure?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Yes'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    await NoteLock.removePin(uri);
    await NoteLock.setUseFingerprint(uri, false);
    _lockedNotes[uri] = false;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('lockedNotes', jsonEncode(_lockedNotes));

    if (mounted) {
      setState(() {});
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Lock removed')));
    }
  }

  Future _list() async {
    if (_currentUri == null) {
      setState(() {
        _entries = [];
        _folders = [];
      });
      return;
    }

    try {
      final files = await _saf.list(_currentUri!);
      final folders = files.where((f) => f.isDir).toList();
      final notes = files
          .where(
            (f) =>
                !f.isDir &&
                f.name.toLowerCase().endsWith('.txt') &&
                !_isTrashedName(f.name),
          )
          .toList();

      DateTime parseDate(dynamic lm) {
        if (lm == null) return DateTime.fromMillisecondsSinceEpoch(0);
        if (lm is DateTime) return lm;
        if (lm is int) return DateTime.fromMillisecondsSinceEpoch(lm);
        if (lm is String) {
          final asInt = int.tryParse(lm);
          if (asInt != null) return DateTime.fromMillisecondsSinceEpoch(asInt);
          final dt = DateTime.tryParse(lm);
          if (dt != null) return dt;
        }
        return DateTime.fromMillisecondsSinceEpoch(0);
      }

      if (_sortMode == SortMode.byDate) {
        // after notes.sort(...)
        // Inside your _list() function, replace the sorting section:

        notes.sort((a, b) {
          final aPinned = _pinnedNotes[a.uri] ?? false;
          final bPinned = _pinnedNotes[b.uri] ?? false;

          // 1. Pinned notes always come first
          if (aPinned && !bPinned) return -1;
          if (!aPinned && bPinned) return 1;

          // 2. If both are pinned (or both are unpinned), use the chosen SortMode
          if (_sortMode == SortMode.byDate) {
            final aDate = a.lastModified ?? 0;
            final bDate = b.lastModified ?? 0;
            return bDate.compareTo(aDate); // Newest first
          } else {
            return a.name.toLowerCase().compareTo(b.name.toLowerCase()); // A-Z
          }
        });
      } else {
        notes.sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
      }

      // Fill content cache for search
      for (final note in notes) {
        if (!_noteContentsCache.containsKey(note.uri)) {
          try {
            final bytes = await _safStream.readFileBytes(note.uri);
            final content = utf8.decode(bytes);
            _noteContentsCache[note.uri] = content.toLowerCase();
          } catch (e) {
            _noteContentsCache[note.uri] = '';
          }
        }
      }

      setState(() {
        _entries = notes;
      });

    } catch (e) {
      setState(() {
        _entries = [];
        _folders = [];
      });
      if (mounted) {
        Fluttertoast.showToast(msg: "Error listing directory");
      }
    }
  }

  Future<bool> _canAccessUri(String? uri) async {
    if (uri == null) return false;
    try {
      await _saf.list(uri);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _showPinDialog(
    String correctPin, {
    bool showEyeIcon = true,
    String? uri, // pass note URI to allow resetting lock
  }) async {
    String enteredPin = '';
    bool unlocked = false;
    bool obscure = false; // PIN hidden by default
    final controller = TextEditingController();
    final focusNode = FocusNode();

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          focusNode.requestFocus();
        });

        return StatefulBuilder(
          builder: (ctx, setState) => AlertDialog(
            title: const Text('Enter PIN'),
            content: TextField(
              controller: controller,
              focusNode: focusNode,
              obscureText: obscure,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'PIN',
                suffixIcon: showEyeIcon
                    ? IconButton(
                        icon: Icon(
                          obscure ? Icons.visibility_off : Icons.visibility,
                        ),
                        onPressed: () => setState(() => obscure = !obscure),
                      )
                    : null,
              ),
              onChanged: (val) => enteredPin = val,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () {
                  if (enteredPin == correctPin && enteredPin.isNotEmpty) {
                    unlocked = true;
                    Navigator.pop(ctx);
                  } else {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Incorrect PIN')),
                    );
                  }
                },
                child: const Text('OK'),
              ),
              if (uri != null)
                TextButton(
                  onPressed: () async {
                    Navigator.pop(ctx); // close PIN dialog
                    await _resetNoteLock(uri);
                  },
                  child: const Text('Forgot PIN?'),
                ),
            ],
          ),
        );
      },
    );

    return unlocked;
  }

  Future _openEntry(SafDocumentFile entry) async {
    if (entry.isDir) {
      if (_currentUri != null) _navStack.add(_currentUri!);
      _currentUri = entry.uri;
      _selectedFolder = entry.uri;
      await _list();
      if (mounted) setState(() {});
      return;
    }

    try {
      final bytes = await _safStream.readFileBytes(entry.uri);
      final content = utf8.decode(bytes);
      if (!mounted) return;

      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => NewNotePage(
            parentUri: _currentUri ?? entry.uri,
            onNoteSaved: _list,
            initialFileName: entry.name,
            initialContent: content,
            folders: _folders,
            selectedFolder: _selectedFolder,
            fontSize: _fontSize,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      Fluttertoast.showToast(msg: "Error reading file");
    }
  }

  Future _goBack() async {
    if (_navStack.isEmpty) return;
    final lastUri = _navStack.removeLast();
    _currentUri = lastUri;
    _selectedFolder = _currentUri;
    _selectedFolderName = _folders
        .firstWhere(
          (f) => f.uri == _selectedFolder,
          orElse: () => SafDocumentFile(
            name: 'Home',
            uri: _selectedFolder ?? '',
            isDir: true,
            length: 0,
            lastModified: 0,
          ),
        )
        .name;

    await _list();
    if (mounted) setState(() {});
  }

  void _toggleSelection(String uri) {
    setState(() {
      if (_selectedUris.contains(uri)) {
        _selectedUris.remove(uri);
      } else {
        _selectedUris.add(uri);
      }
    });
  }

  void _toggleSelectAll() {
    setState(() {
      if (_selectedUris.length == _entries.length) {
        _selectedUris.clear();
      } else {
        _selectedUris.clear();
        _selectedUris.addAll(_entries.map((e) => e.uri));
      }
    });
  }

  String getDayOrdinal(int day) {
    if (day >= 11 && day <= 13) return 'th';
    switch (day % 10) {
      case 1:
        return 'st';
      case 2:
        return 'nd';
      case 3:
        return 'rd';
      default:
        return 'th';
    }
  }

  String formatDateWithOrdinal(DateTime date) {
    final day = date.day;
    final suffix = getDayOrdinal(day);
    final month = DateFormat('MMMM').format(date);
    final year = date.year;
    return '$day$suffix $month $year';
  }

  String _formatDateTime(dynamic dateTime) {
    if (dateTime == null) return '';
    DateTime? dt;
    if (dateTime is DateTime) {
      dt = dateTime;
    } else if (dateTime is int) {
      dt = DateTime.fromMillisecondsSinceEpoch(dateTime);
    } else if (dateTime is String) {
      final asInt = int.tryParse(dateTime);
      if (asInt != null) {
        dt = DateTime.fromMillisecondsSinceEpoch(asInt);
      } else {
        dt = DateTime.tryParse(dateTime);
      }
    }
    if (dt == null) return '';
    return formatDateWithOrdinal(dt);
  }

  Future _deleteSelected() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Move selected to Recycle Bin?'),
        content: const Text('You can restore them later from the Recycle Bin.'),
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

    if (confirmed != true) return;

    final List<String> errors = [];

    for (final uri in _selectedUris) {
      try {
        final entry = _entries.firstWhere(
          (e) => e.uri == uri,
          orElse: () => throw 'Not found',
        );
        if (entry.isDir) continue; // ignore folders
        final trashedName = _makeTrashName(entry.name);
        await _saf.rename(entry.uri, false, trashedName);
      } catch (e) {
        errors.add('$uri: $e');
      }
    }

    _selectedUris.clear();
    await _list();

    if (!mounted) return;

    if (errors.isEmpty) {
      // ✅ Success message at top for 2 seconds
      Fluttertoast.showToast(msg: "moved to Trash");
    } else {
      // Error case stays as snackbar (or you can also showTopMessage)
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error deleting some items:\n${errors.join('\n')}'),
        ),
      );
    }
  }

  Future _resetFontSize() async {
    await _saveFontSize(20);
  }

  Future _loadFontSize() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _fontSize = prefs.getDouble('fontSize') ?? 17;
    });
  }

  Future _saveFontSize(double newSize) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('fontSize', newSize);
    setState(() {
      _fontSize = newSize;
    });
  }

  void _showFontSizeDialog() {
    double tempSize = _fontSize;
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Select Font Size'),
          content: StatefulBuilder(
            builder: (context, setDialogState) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Aa (Size: ${tempSize.toInt()})',
                    style: TextStyle(fontSize: tempSize),
                  ),
                  Slider(
                    value: tempSize,
                    min: 12,
                    max: 30,
                    divisions: 18,
                    onChanged: (value) {
                      setDialogState(() => tempSize = value);
                    },
                  ),
                ],
              );
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () async {
                await _saveFontSize(tempSize);
                if (mounted) Navigator.pop(context);
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
  }
  Widget _buildHomeTab(List<SafDocumentFile> filteredEntries) {
    if (_currentUri == null && _savedLastUri != null) {
      return Center(
        child: ElevatedButton(
          onPressed: _openLastFolder,
          child: const Text('Continue where you left off'),
        ),
      );
    }

    if (filteredEntries.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.note_outlined, size: 60, color: Colors.grey),
            const SizedBox(height: 12),
            Text(
              _searchQuery.isNotEmpty
                  ? '🔍 No results for "$_searchQuery"'
                  : '📂 No notes found in this folder',
              style: const TextStyle(fontSize: 18, color: Colors.grey),
            ),
            const SizedBox(height: 8),
            if (_searchQuery.isEmpty)
              const Text(
                'Tap the + button to create a new note',
                style: TextStyle(fontSize: 15, color: Colors.blueGrey),
              ),
          ],
        ),
      );
    }

    return Scrollbar(
      thumbVisibility: true,
      thickness: 3,
      radius: const Radius.circular(10),
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(
          12,   // left
          8,    // top
          12,   // right
          90,   // 👈 bottom padding for FAB
        ),
        itemCount: filteredEntries.length,
        itemBuilder: (_, i) {
          final e = filteredEntries[i];
          final isSelected = _selectedUris.contains(e.uri);

          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              decoration: BoxDecoration(
                color:
                isSelected ? Colors.indigo.shade100 : Colors.white,
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black12,
                    blurRadius: 3,
                    offset: Offset(0, 1),
                  ),
                ],
              ),
              child: InkWell(
                onTap: () async {
                  if (_isSelectionMode) {
                    _toggleSelection(e.uri);
                    return;
                  }

                  final pin = await NoteLock.getPin(e.uri);
                  if (pin != null) {
                    bool unlocked =
                    await NoteLock.authenticateBiometric();
                    if (!unlocked) {
                      unlocked = await _showPinDialog(
                        pin,
                        showEyeIcon: true,
                        uri: e.uri,
                      );
                    }
                    if (!unlocked) return;
                  }
                  _openEntry(e);
                },
                onLongPress: () {
                  if (!e.isDir) {
                    _toggleSelection(e.uri);
                  }
                },
                child: ListTile(
                  leading: _isSelectionMode && !e.isDir
                      ? Checkbox(
                    value: isSelected,
                    onChanged: (_) =>
                        _toggleSelection(e.uri),
                  )
                      : Icon(
                    e.isDir ? Icons.folder : Icons.note,
                    color: e.isDir
                        ? Colors.indigo
                        : Colors.grey.shade700,
                  ),
                  title: Text(
                    e.name.endsWith('.txt')
                        ? e.name.replaceAll('.txt', '')
                        : e.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: _fontSize,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: e.isDir
                      ? null
                      : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_getPreviewText(e.uri).isNotEmpty)
                        Text(
                          _getPreviewText(e.uri),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: _fontSize - 3,
                            color: Colors.grey.shade700,
                          ),
                        ),
                      const SizedBox(height: 4),
                      Text(
                        _formatDateTime(e.lastModified),
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.grey,
                        ),
                      ),
                    ],
                  ),
                  trailing: !_isSelectionMode
                      ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // 📌 PIN ICON
                      if (_pinnedNotes[e.uri] == true)
                        GestureDetector(
                          onTap: () {
                            _togglePin(e.uri); // unpin on tap
                          },
                          child: const Padding(
                            padding: EdgeInsets.only(right: 6),
                            child: Icon(
                              Icons.push_pin,
                              size: 18,
                              color: Colors.orange,
                            ),
                          ),
                        ),

                      // 🔒 LOCK ICON
                      if (_lockedNotes[e.uri] == true)
                        const Padding(
                          padding: EdgeInsets.only(right: 6),
                          child: Icon(
                            Icons.lock,
                            size: 18,
                            color: Colors.blueGrey,
                          ),
                        ),

                      // ⋮ MENU
                      PopupMenuButton<String>(
                        onSelected: (value) async {
                          switch (value) {
                            case 'pin':
                              _togglePin(e.uri);
                              break;
                            case 'lock':
                              _toggleLock(e.uri);
                              break;
                            case 'copy':
                              try {
                                final bytes = await _safStream.readFileBytes(e.uri);
                                final content = utf8.decode(bytes);
                                await Clipboard.setData(
                                  ClipboardData(text: content),
                                );
                                Fluttertoast.showToast(msg: "Copied to clipboard");
                              } catch (_) {
                                Fluttertoast.showToast(msg: "Failed to copy");
                              }
                              break;
                            case 'share':
                              final bytes = await _safStream.readFileBytes(e.uri);
                              Share.share(utf8.decode(bytes), subject: e.name);
                              break;
                            case 'delete':
                              _deleteNote(e);
                              break;
                          }
                        },
                        itemBuilder: (_) {
                          final bool isPinned = _pinnedNotes[e.uri] ?? false;
                          final bool isLocked = _lockedNotes[e.uri] ?? false;

                          return [
                            PopupMenuItem(
                              value: 'pin',
                              child: Row(
                                children: [
                                  Icon(
                                    isPinned
                                        ? Icons.push_pin
                                        : Icons.push_pin_outlined,
                                    color: Colors.orange,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 12),
                                  Text(isPinned ? 'Unpin' : 'Pin'),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              value: 'lock',
                              child: Row(
                                children: [
                                  Icon(
                                    isLocked ? Icons.lock : Icons.lock_open,
                                    color: Colors.blue,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 12),
                                  Text(isLocked ? 'Unlock' : 'Lock'),
                                ],
                              ),
                            ),
                            const PopupMenuItem(
                              value: 'copy',
                              child: Row(
                                children: [
                                  Icon(Icons.copy_outlined,
                                      color: Colors.indigo, size: 20),
                                  SizedBox(width: 12),
                                  Text('Copy'),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              value: 'move',
                              child: Row(
                                children: const [
                                  Icon(Icons.drive_file_move, color: Colors.teal, size: 20),
                                  SizedBox(width: 12),
                                  Text('Move'),
                                ],
                              ),
                            ),

                            const PopupMenuItem(
                              value: 'share',
                              child: Row(
                                children: [
                                  Icon(Icons.share_outlined,
                                      color: Colors.green, size: 20),
                                  SizedBox(width: 12),
                                  Text('Share'),
                                ],
                              ),
                            ),
                            const PopupMenuDivider(),
                            const PopupMenuItem(
                              value: 'delete',
                              child: Row(
                                children: [
                                  Icon(Icons.delete_outline,
                                      color: Colors.red, size: 20),
                                  SizedBox(width: 12),
                                  Text('Delete',
                                      style: TextStyle(color: Colors.red)),
                                ],
                              ),
                            ),
                          ];
                        },
                      ),
                    ],
                  )
                      : null,

                ),
              ),
            ),
          );
        },
      ),
    );
  }
  Widget _buildFoldersTab() {
    if (_allFolders.isEmpty) {
      return const Center(
        child: Text(
          'No folders found',
          style: TextStyle(color: Colors.grey),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 90), // 👈 FAB space
      itemCount: _allFolders.length,
      itemBuilder: (_, i) {
        final folder = _allFolders[i];

        return ListTile(
          leading: const Icon(Icons.folder, color: Colors.indigo),
          title: Text(
            folder.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),

          // 👉 TAP = OPEN FOLDER
          onTap: () async {
            await _onFolderSelected(folder.uri);
            setState(() {
              _currentTabIndex = 0; // go to Home
            });
          },

          // 👉 EDIT / DELETE MENU
          trailing: PopupMenuButton<String>(
            onSelected: (value) async {
              switch (value) {
                case 'rename':
                  await _renameFolder(folder);
                  break;

                case 'delete':
                  await _deleteFolder(folder);
                  break;
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'rename',
                child: Row(
                  children: [
                    Icon(Icons.edit, size: 18, color: Colors.blue),
                    SizedBox(width: 8),
                    Text('Rename'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'delete',
                child: Row(
                  children: [
                    Icon(Icons.delete, size: 18, color: Colors.red),
                    SizedBox(width: 8),
                    Text(
                      'Delete',
                      style: TextStyle(color: Colors.red),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }



  @override
  Widget build(BuildContext context) {
    final filteredEntries = _entries.where((e) {
      final queryLower = _searchQuery.toLowerCase();
      final content = _noteContentsCache[e.uri] ?? '';
      return e.name.toLowerCase().contains(queryLower) ||
          content.contains(queryLower);
    }).toList();

    List<SafDocumentFile> displayFolders = List.from(_folders);
    if (_selectedFolder != null &&
        !_folders.any((f) => f.uri == _selectedFolder)) {
      displayFolders.insert(
        0,
        SafDocumentFile(
          name: _selectedFolderName ?? 'Home',
          uri: _selectedFolder ?? '',
          isDir: true,
          length: 0,
          lastModified: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    }

    return WillPopScope(
      onWillPop: () async {
        if (_isSelectionMode) {
          setState(() => _selectedUris.clear());
          return false;
        } else if (_navStack.isNotEmpty) {
          await _goBack();
          return false;
        } else if (_currentUri != null && _currentUri != _savedLastUri) {
          _currentUri = _savedLastUri;
          await _list();
          setState(() {});
          return false;
        }
        return true;
      },
      child: Scaffold(
        drawer: AppDrawer(
          onMenuSelected: (menuItem) {
            switch (menuItem) {
              case 'themeColor':
                _showThemeColorDialog();
                break;
              case 'settings':
                break;
              case 'export':
                break;
              case 'import':
                break;
              case 'fontSize':
                _showFontSizeDialog();
                break;
              case 'recycleBin':
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => TrashPage(onRestore: _list),
                  ),
                );
                break;
            }
          },
          pickFolder: _pickFolder,

          // UPDATED: pass a fixed root folder URI
          initialRootFolder:
              'content://com.android.externalstorage.documents/tree/primary%3ADownload%2Ffastnote/document/primary%3ADownload%2Ffastnote',

          // Pass last selected folder only for dropdown highlight
          lastSelectedFolder: _selectedFolder,

          onFolderSelected: (folderUri) async {
            await _onFolderSelected(
              folderUri,
            ); // Handle folder selection callback
          },
        ),

        appBar: AppBar(
          backgroundColor: Colors.indigo.shade700,
          elevation: 6,
          title: const Text(
            'My  Notes',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.5,
            ),
          ),

          leading: _isSelectionMode
              ? IconButton(
                  icon: const Icon(Icons.close, size: 28),
                  onPressed: () => setState(() => _selectedUris.clear()),
                  tooltip: 'Cancel Selection',
                )
              : Builder(
                  builder: (context) => IconButton(
                    icon: const Icon(Icons.menu),
                    onPressed: () => Scaffold.of(context).openDrawer(),
                  ),
                ),

          actions: [
            IconButton(
              icon: Image.asset(
                'assets/trade.png',
                width: 26,
                height: 26,
                fit: BoxFit.contain,
                errorBuilder: (context, error, stackTrace) => const Icon(
                  Icons.bar_chart,
                  color: Colors.white,
                  size: 26,
                ),
              ),
              tooltip: 'Trading Tracker',
              onPressed: () {
                if (_savedLastUri == null) {
                  Fluttertoast.showToast(msg: "Pick a folder first");
                  return;
                }

                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => TradingTrackerPage(
                      folderUri: _currentUri!,
                    ),
                  ),
                );
              },
            ),

            if (!_isSelectionMode)
              IconButton(
                // Use Image.asset for your colored PNG
                icon: Image.asset(
                  'assets/increase.png',
                  width: 26,
                  height: 26,
                  fit: BoxFit.contain,
                  errorBuilder: (context, error, stackTrace) => const Icon(
                    Icons.account_balance_wallet,
                    color: Colors.white,
                    size: 26,
                  ),
                ),
                tooltip: 'Add Expense',
                onPressed: () {
                  if (_currentUri == null) {
                    Fluttertoast.showToast(msg: "Pick a folder first");
                    return;
                  }

                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => AddExpensePage(folderUri: _currentUri!),
                    ),
                  );
                },
              ),
            if (_isSelectionMode) ...[
              IconButton(
                icon: Icon(
                  _selectedUris.length == _entries.length
                      ? Icons.check_box
                      : Icons.check_box_outline_blank,
                  size: 26,
                ),
                onPressed: _toggleSelectAll,
                tooltip: _selectedUris.length == _entries.length
                    ? 'Deselect All'
                    : 'Select All',
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline, size: 26),
                onPressed: _deleteSelected,
                tooltip: 'Move to Recycle Bin',
              ),
            ],

            PopupMenuButton<String>(
              onSelected: (value) async {
                switch (value) {
                  case 'sortByName':
                    setState(() => _sortMode = SortMode.byName);
                    await _list();
                    break;

                  case 'sortByDate':
                    setState(() => _sortMode = SortMode.byDate);
                    await _list();
                    break;

                  case 'fontSize':
                    final selected = await showDialog<int>(
                      context: context,
                      builder: (context) => SimpleDialog(
                        title: const Text('Select Font Size'),
                        children: [
                          ...List.generate(19, (i) {
                            final size = 12 + i;
                            final isSelected = size == _fontSize.round();
                            return SimpleDialogOption(
                              onPressed: () => Navigator.pop(context, size),
                              child: Row(
                                children: [
                                  if (isSelected)
                                    Container(
                                      width: 12,
                                      height: 12,
                                      margin: const EdgeInsets.only(right: 8),
                                      decoration: BoxDecoration(
                                        color: Theme.of(context).colorScheme.primary,
                                        shape: BoxShape.circle,
                                      ),
                                    )
                                  else
                                    const SizedBox(width: 20),
                                  Text(
                                    size.toString(),
                                    style: TextStyle(
                                      fontWeight: isSelected
                                          ? FontWeight.bold
                                          : FontWeight.normal,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                          const Divider(),
                          SimpleDialogOption(
                            onPressed: () => Navigator.pop(context, 0),
                            child: Text(
                              'Reset to Default (20)',
                              style: TextStyle(
                                fontWeight: _fontSize.round() == 20
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );

                    if (selected != null) {
                      if (selected == 0) {
                        await _resetFontSize();
                      } else {
                        await _saveFontSize(selected.toDouble());
                      }
                      setState(() {});
                    }
                    break;

                  case 'search':
                    setState(() {
                      _isSearching = !_isSearching;
                      if (!_isSearching) {
                        _searchQuery = '';
                        _searchController.clear();
                      }
                    });
                    break;

                  case 'salary':
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const SalaryAgeCalculatorScreen(),
                      ),
                    );
                    break;
                }
              },
              itemBuilder: (context) => const [
                PopupMenuItem(
                  value: 'sortByName',
                  child: Row(
                    children: [
                      Icon(Icons.sort_by_alpha, size: 20, color: Colors.purple),
                      SizedBox(width: 8),
                      Text('Sort by Name'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'sortByDate',
                  child: Row(
                    children: [
                      Icon(Icons.date_range, size: 20, color: Colors.teal),
                      SizedBox(width: 8),
                      Text('Sort by Date'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'search',
                  child: Row(
                    children: [
                      Icon(Icons.search, size: 20, color: Colors.blue),
                      SizedBox(width: 8),
                      Text('Search Notes'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'fontSize',
                  child: Row(
                    children: [
                      Icon(Icons.format_size, size: 20, color: Colors.deepOrange),
                      SizedBox(width: 8),
                      Text('Font Size'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'salary',
                  child: Row(
                    children: [
                      Icon(Icons.attach_money, size: 20, color: Colors.green),
                      SizedBox(width: 8),
                      Text('Salary/age Calculator'),
                    ],
                  ),
                ),
                PopupMenuDivider(),
              ],
              icon: const Icon(Icons.more_vert),
              tooltip: 'Menu',
            ),
          ],

        ),

        body: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [Colors.indigo.shade50, Colors.indigo.shade100],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
          padding: const EdgeInsets.symmetric(vertical: 12), // 👈 removed horizontal
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_isSearching)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: TextField(
                    autofocus: true,
                    focusNode: _searchFocusNode,
                    controller: _searchController,
                    decoration: InputDecoration(
                      hintText: 'Search notes...',
                      prefixIcon: const Icon(Icons.search, color: Colors.blue),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          setState(() {
                            _searchController.clear();
                            _searchQuery = '';
                            _isSearching = false; // close the search box
                          });
                        },
                      ),
                      filled: true,
                      fillColor: Colors.grey[200],
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onChanged: (value) {
                      setState(() {
                        _searchQuery = value.toLowerCase();
                      });
                    },
                  ),
                ),
              // 🔽 SELECTED FOLDER NAME BAR (ONLY HOME TAB)
              if (_currentTabIndex == 0)
                _buildBreadcrumbs(),

              Expanded(
                child: _currentTabIndex == 0
                // 🏠 HOME TAB → NOTES (existing UI moved into method)
                    ? _buildHomeTab(filteredEntries)

                // 📁 FOLDERS TAB → ONLY folders list
                    : _buildFoldersTab(),
              ),
            ],
          ),
        ),
        bottomNavigationBar: BottomNavigationBar(
          currentIndex: _currentTabIndex,
          onTap: (index) {
            setState(() {
              _currentTabIndex = index;
            });
          },
          selectedItemColor: Colors.indigo,
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.home),
              label: 'Home',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.folder),
              label: 'Folders',
            ),
          ],
        ),

        floatingActionButton:
        (!_isSelectionMode && _currentTabIndex == 0)
        // 🏠 HOME TAB → ADD NOTE
            ? FloatingActionButton(
          onPressed: () {
            if (_currentUri == null) {
              Fluttertoast.showToast(msg: "Pick a folder first");
              return;
            }
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => NewNotePage(
                  parentUri: _currentUri!,
                  onNoteSaved: _list,
                  initialFileName: null,
                  initialContent: null,
                  folders: _folders,
                  selectedFolder: _selectedFolder,
                  fontSize: _fontSize,
                ),
              ),
            );
          },
          backgroundColor: Colors.indigo,
          foregroundColor: Colors.white,
          elevation: 6,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          tooltip: 'New Note',
          child: const Icon(Icons.add, size: 28),
        )

        // 📁 FOLDERS TAB → CREATE FOLDER
            : (!_isSelectionMode && _currentTabIndex == 1)
            ? FloatingActionButton(
          onPressed: _createFolder,
          backgroundColor: Colors.indigo,
          foregroundColor: Colors.white,
          elevation: 6,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          tooltip: 'Create Folder',
          child: const Icon(Icons.create_new_folder, size: 26),
        )
            : null,

      ),
    );
  }
}
