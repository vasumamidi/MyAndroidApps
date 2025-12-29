import 'package:flutter/material.dart';
import 'package:saf_util/saf_util_platform_interface.dart';

class FolderDropdown extends StatelessWidget {
  final List<SafDocumentFile> folders;
  final String? selectedFolder;
  final Function(String uri) onFolderSelected;

  const FolderDropdown({
    super.key,
    required this.folders,
    required this.selectedFolder,
    required this.onFolderSelected,
  });

  @override
  Widget build(BuildContext context) {
    if (folders.isEmpty) return const SizedBox.shrink();

    const String defaultFolderUri = 'default';
    const String defaultFolderName = 'Default';

    // Always keep "Default" first, remove any "Default" from folders
    final List<DropdownMenuItem<String>> dropdownItems = [
      const DropdownMenuItem(
        value: defaultFolderUri,
        enabled: false,
        child: Text(
          defaultFolderName,
          style: TextStyle(
            color: Colors.grey,
            fontSize: 16,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      ...folders.where((folder) => folder.name != defaultFolderName).map((folder) {
        return DropdownMenuItem(
          value: folder.uri,
          child: Row(
            children: [
              Icon(Icons.folder, color: Colors.indigo.shade600, size: 20),
              const SizedBox(width: 8),
              Text(
                folder.name,
                style: const TextStyle(
                  color: Colors.black,
                  fontSize: 16,
                ),
              ),
            ],
          ),
        );
      }).toList(),
    ];

    // Pick selectedFolder if valid, otherwise use Default
    final currentValue =
    (selectedFolder != null &&
        (folders.any((f) => f.uri == selectedFolder) ||
            selectedFolder == defaultFolderUri))
        ? selectedFolder
        : defaultFolderUri;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.indigo.shade100,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.indigo.shade300),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              dropdownColor: Colors.white,
              value: currentValue,
              icon: const Icon(Icons.arrow_drop_down, color: Colors.indigo),
              isExpanded: true,
              items: dropdownItems,
              onChanged: (uri) {
                if (uri != null && uri != defaultFolderUri) {
                  onFolderSelected(uri);
                }
              },
            ),
          ),
        ),
        const SizedBox(height: 8),
        const Divider(
          color: Colors.indigoAccent,
          thickness: 1,
        ),
      ],
    );
  }
}
