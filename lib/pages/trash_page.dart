import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:saf_util/saf_util.dart';
import 'package:saf_util/saf_util_platform_interface.dart';

class TrashPage extends StatefulWidget {
  final VoidCallback? onRestore;

  const TrashPage({Key? key, this.onRestore}) : super(key: key);

  @override
  State<TrashPage> createState() => _TrashPageState();
}

class _TrashPageState extends State<TrashPage> {
  final SafUtil _saf = SafUtil();
  final List<SafDocumentFile> _trashed = [];
  final Set<SafDocumentFile> _selected = {};
  bool _loading = true;
  String? _rootUri;

  bool _isTrashedName(String name) => name.startsWith('.trash__');

  String _originalNameFrom(String trashName) {
    final first = trashName.indexOf('__');
    if (first == -1) return trashName;
    final second = trashName.indexOf('__', first + 2);
    if (second == -1) return trashName;
    return trashName.substring(second + 2);
  }

  Future<void> _loadRoot() async {
    final prefs = await SharedPreferences.getInstance();
    _rootUri = prefs.getString('selectedFolderUri');
  }

  Future<void> _collectTrash(String uri) async {
    try {
      final list = await _saf.list(uri);
      for (final f in list) {
        if (f.isDir) {
          await _collectTrash(f.uri);
        } else if (_isTrashedName(f.name)) {
          _trashed.add(f);
        }
      }
    } catch (_) {}
  }

  Future<void> _refresh({bool clearSelection = true}) async {
    setState(() {
      _loading = true;
      _trashed.clear();
      if (clearSelection) _selected.clear();
    });
    await _loadRoot();
    if (_rootUri != null) {
      await _collectTrash(_rootUri!);
    }
    if (mounted) setState(() => _loading = false);
  }

  String _appendSuffix(String name, String suffix) {
    final dot = name.lastIndexOf('.');
    if (dot <= 0) return '$name$suffix';
    return '${name.substring(0, dot)}$suffix${name.substring(dot)}';
  }

  // --- Single file restore ---
  Future<void> _restore(SafDocumentFile f) async {
    final original = _originalNameFrom(f.name);
    try {
      await _saf.rename(f.uri, false, original);
    } catch (_) {
      final fallback = _appendSuffix(original, ' (restored)');
      try {
        await _saf.rename(f.uri, false, fallback);
      } catch (_) {}
    }
    await _refresh();
    widget.onRestore?.call();
  }

  // --- Restore All ---
  Future<void> _restoreAll() async {
    if (_trashed.isEmpty) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Restore All?'),
        content: const Text('This will restore all notes in the Recycle Bin.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Restore')),
        ],
      ),
    );

    if (ok != true) return;

    int restoredCount = 0;

    for (final f in List<SafDocumentFile>.from(_trashed)) {
      final original = _originalNameFrom(f.name);
      try {
        await _saf.rename(f.uri, false, original);
        restoredCount++;
      } catch (_) {
        final fallback = _appendSuffix(original, ' (restored)');
        try {
          await _saf.rename(f.uri, false, fallback);
          restoredCount++;
        } catch (_) {}
      }
    }

    _selected.clear();
    await _refresh();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Restored $restoredCount item(s)')),
    );
  }

  // --- Empty bin ---
  Future<void> _emptyBin() async {
    if (_trashed.isEmpty) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Empty Recycle Bin?'),
        content: const Text('This will permanently delete all trashed notes.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );

    if (ok != true) return;

    int deletedCount = 0;

    for (final f in List<SafDocumentFile>.from(_trashed)) {
      try {
        await _saf.delete(f.uri, false);
        deletedCount++;
      } catch (_) {}
    }

    await _refresh();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Deleted $deletedCount item(s)')),
    );
  }

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  @override
  Widget build(BuildContext context) {
    final isSelecting = _selected.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: Text(isSelecting ? '${_selected.length} selected' : 'Recycle Bin'),
        actions: [
          if (!isSelecting)
            IconButton(icon: const Icon(Icons.restore), tooltip: 'Restore All', onPressed: _trashed.isEmpty ? null : _restoreAll),
          if (!isSelecting)
            IconButton(icon: const Icon(Icons.delete_forever_outlined), tooltip: 'Empty Bin', onPressed: _trashed.isEmpty ? null : _emptyBin),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _rootUri == null
          ? Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: const [
            Icon(Icons.folder_open, size: 64, color: Colors.grey),
            SizedBox(height: 16),
            Text('Pick a folder first from the menu', style: TextStyle(fontSize: 16)),
          ],
        ),
      )
          : _trashed.isEmpty
          ? Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: const [
            Icon(Icons.delete_outline, size: 64, color: Colors.grey),
            SizedBox(height: 16),
            Text('Recycle Bin is empty', style: TextStyle(fontSize: 16)),
          ],
        ),
      )
          : ListView.builder(
        itemCount: _trashed.length,
        itemBuilder: (_, i) {
          final f = _trashed[i];
          final displayName = _originalNameFrom(f.name);
          final selected = _selected.contains(f);
          return AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: BoxDecoration(
              color: selected ? Colors.blue.shade100 : Colors.white,
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.05),
                  blurRadius: 4,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: ListTile(
              leading: const Icon(Icons.note, size: 28),
              title: Text(
                displayName.replaceAll('.txt', ''),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text('In Recycle Bin'),
              trailing: !isSelecting
                  ? Wrap(
                spacing: 8,
                children: [
                  IconButton(
                      icon: const Icon(Icons.restore),
                      tooltip: 'Restore',
                      onPressed: () => _restore(f)),
                  IconButton(
                      icon: const Icon(Icons.delete_forever),
                      tooltip: 'Delete forever',
                      onPressed: () => _saf.delete(f.uri, false).then((_) => _refresh())),
                ],
              )
                  : null,
              onTap: () {
                setState(() {
                  if (_selected.contains(f)) {
                    _selected.remove(f);
                  } else {
                    _selected.add(f);
                  }
                });
              },
              onLongPress: () {
                setState(() {
                  if (_selected.contains(f)) {
                    _selected.remove(f);
                  } else {
                    _selected.add(f);
                  }
                });
              },
            ),
          );
        },
      ),
      floatingActionButton: isSelecting
          ? FloatingActionButton.extended(
        onPressed: _restoreAll,
        icon: const Icon(Icons.restore),
        label: const Text('Restore Selected'),
      )
          : null,
    );
  }
}
