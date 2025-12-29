import 'package:flutter/material.dart';
import 'package:saf_util/saf_util.dart';
import 'package:saf_util/saf_util_platform_interface.dart';

class AppDrawer extends StatefulWidget {
  final Function(String) onMenuSelected;
  final VoidCallback? pickFolder;
  final Function(String) onFolderSelected;
  final String initialRootFolder; // always pass the fixed root
  final String? lastSelectedFolder; // just for dropdown selection

  const AppDrawer({
    Key? key,
    required this.onMenuSelected,
    this.pickFolder,
    required this.onFolderSelected,
    required this.initialRootFolder,
    this.lastSelectedFolder,
  }) : super(key: key);

  @override
  _AppDrawerState createState() => _AppDrawerState();
}

class _AppDrawerState extends State<AppDrawer> {
  final SafUtil _saf = SafUtil();

  List<SafDocumentFile> _folders = [];
  String? _selectedFolder;
  bool _loadingFolders = false;

  @override
  void initState() {
    super.initState();
    // Default selection: lastSelectedFolder, else root
    _selectedFolder = widget.lastSelectedFolder ?? widget.initialRootFolder;

    debugPrint('AppDrawer fixed root folder URI: ${widget.initialRootFolder}');
    _loadAllFoldersRecursively(widget.initialRootFolder);
  }

  Future<void> _loadAllFoldersRecursively(String uri) async {
    if (_loadingFolders) return;
    _loadingFolders = true;

    // Clear existing folders and update selected folder before loading new folders
    if (mounted) {
      setState(() {
        _folders.clear();
        _selectedFolder = uri;
      });
    }

    List<SafDocumentFile> allFolders = [];

    Future<void> _traverse(String currentUri) async {
      try {
        var files = await _saf.list(currentUri);
        var folders = files.where((f) => f.isDir).toList();

        // Avoid duplicates
        folders = folders
            .where((f) => !allFolders.any((af) => af.uri == f.uri))
            .toList();

        allFolders.addAll(folders);

        for (var folder in folders) {
          await _traverse(folder.uri);
        }
      } catch (e) {
        // silently ignore errors
      }
    }

    await _traverse(uri);

    if (mounted) {
      setState(() {
        _folders = allFolders;

        // Ensure selected folder is in the list
        if (_selectedFolder != null &&
            !_folders.any((f) => f.uri == _selectedFolder)) {
          _folders.insert(
            0,
            SafDocumentFile(
              uri: _selectedFolder!,
              name: _extractFolderName(_selectedFolder!),
              isDir: true,
              length: 0,
              lastModified: 0,
            ),
          );
        }

        // Remove duplicates by URI
        final uriSet = <String>{};
        _folders = _folders.where((f) {
          if (uriSet.contains(f.uri)) return false;
          uriSet.add(f.uri);
          return true;
        }).toList();
      });
    }

    _loadingFolders = false;
  }

  String _extractFolderName(String uri) {
    if (uri.contains('%3A')) {
      final decoded = Uri.decodeComponent(uri);
      return decoded.split('/').last.isEmpty ? "Root" : decoded.split('/').last;
    } else {
      final last = uri.split('/').last;
      return last.isEmpty ? "Root" : last;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Drawer(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          DrawerHeader(
            decoration: BoxDecoration(color: Colors.indigo.shade700),
            child: const Text(
              'Safe Notepad Menu',
              style: TextStyle(color: Colors.white, fontSize: 24),
            ),
          ),

          // Folder selection dropdown
          // Padding(
          //   padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          //   child: ConstrainedBox(
          //     constraints: const BoxConstraints(maxWidth: 300),
          //     child: DropdownButtonFormField<String>(
          //       isExpanded: true,
          //       value: _folders.any((f) => f.uri == _selectedFolder)
          //           ? _selectedFolder
          //           : null,
          //       decoration: InputDecoration(
          //         labelText: 'Select Folder',
          //         border: OutlineInputBorder(
          //           borderRadius: BorderRadius.circular(8),
          //         ),
          //         contentPadding: const EdgeInsets.symmetric(
          //           horizontal: 12,
          //           vertical: 12,
          //         ),
          //       ),
          //       items: _folders
          //           .map(
          //             (folder) => DropdownMenuItem<String>(
          //           value: folder.uri,
          //           child: Text(
          //             _extractFolderName(folder.uri),
          //             overflow: TextOverflow.ellipsis,
          //           ),
          //         ),
          //       )
          //           .toList(),
          //       onChanged: (uri) {
          //         if (uri != null) {
          //           setState(() {
          //             _selectedFolder = uri; // dropdown selection only
          //           });
          //           widget.onFolderSelected(uri);
          //           Navigator.of(context).pop();
          //         }
          //       },
          //     ),
          //   ),
          // ),

          ListTile(
            leading: const Icon(Icons.folder_open, size: 26),
            title: const Text('Pick Folder Path'),
            onTap: () {
              Navigator.pop(context);
              widget.pickFolder?.call();
            },
          ),

          ListTile(
            leading: const Icon(Icons.delete_outline, size: 26),
            title: const Text('Recycle Bin'),
            onTap: () {
              Navigator.pop(context);
              widget.onMenuSelected('recycleBin');
            },
          ),
        ],
      ),
    );
  }
}
