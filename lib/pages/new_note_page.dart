import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart'; // Add for persistent storage
import 'package:saf_stream/saf_stream.dart';
import 'package:saf_util/saf_util.dart';
import 'package:saf_util/saf_util_platform_interface.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_linkify/flutter_linkify.dart';
import 'package:url_launcher/url_launcher.dart';
import 'dart:async';
import 'package:fluttertoast/fluttertoast.dart';

class NewNotePage extends StatefulWidget {
  final String parentUri;
  final Future Function() onNoteSaved;
  final String? initialFileName;
  final String? initialContent;
  final List folders;
  final String? selectedFolder;
  late String _originalContent;

  NewNotePage({
    super.key,
    required this.parentUri,
    required this.onNoteSaved,
    this.initialFileName,
    this.initialContent,
    required this.folders,
    required this.selectedFolder,
    required double fontSize,
  }) {
    _originalContent = initialContent ?? '';
  }

  @override
  State<NewNotePage> createState() => _NewNotePageState();
}

class PhoneNumberLinkifier extends Linkifier {
  const PhoneNumberLinkifier();

  @override
  List<LinkifyElement> parse(
      List<LinkifyElement> elements,
      LinkifyOptions options,
      ) {
    final phoneRegex = RegExp(r'(\+?\d{10,15})'); // Matches 10–15 digit numbers

    final List<LinkifyElement> list = [];

    for (final element in elements) {
      if (element is TextElement) {
        final matches = phoneRegex.allMatches(element.text);
        if (matches.isEmpty) {
          list.add(element);
        } else {
          int start = 0;
          for (final match in matches) {
            if (match.start != start) {
              list.add(TextElement(element.text.substring(start, match.start)));
            }
            final number = match.group(0)!;
            list.add(UrlElement('tel:$number'));
            start = match.end;
          }
          if (start < element.text.length) {
            list.add(TextElement(element.text.substring(start)));
          }
        }
      } else {
        list.add(element);
      }
    }
    return list;
  }
}

class _NewNotePageState extends State<NewNotePage> {
  late final TextEditingController _titleController;
  late final TextEditingController _noteContentController;
  bool _isEditing = false;
  String? _fileName;
  final SafStream _safStream = SafStream();
  final SafUtil _saf = SafUtil();
  late String _originalContent;
  final FocusNode _contentFocusNode = FocusNode();
  late String _originalTitle;

  bool _isEdited = false;

  double _fontSize = 17;

  @override
  void initState() {
    super.initState();
    _loadFontSize();

    _titleController = TextEditingController(
      text: widget.initialFileName != null
          ? (widget.initialFileName!.endsWith('.txt')
          ? widget.initialFileName!.substring(
        0,
        widget.initialFileName!.length - 4,
      )
          : widget.initialFileName)
          : '',
    );

    _noteContentController = TextEditingController(
      text: widget.initialContent ?? '',
    );

    _originalTitle = _titleController.text;
    _originalContent = _noteContentController.text;

    _noteContentController.addListener(() {
      setState(() {
        _isEdited =
            _noteContentController.text != _originalContent ||
                _titleController.text != _originalTitle;
      });
    });

    _titleController.addListener(() {
      setState(() {
        _isEdited =
            _titleController.text != _originalTitle ||
                _noteContentController.text != _originalContent;
      });
    });

    _fileName = widget.initialFileName;
    _isEditing = (_fileName == null);
  }

  Future _loadFontSize() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _fontSize = prefs.getDouble('noteFontSize') ?? 20;
    });
  }

  Future _saveFontSize(double newSize) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('noteFontSize', newSize);
    setState(() {
      _fontSize = newSize;
    });
  }

  Future _resetFontSize() async {
    await _saveFontSize(20);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _noteContentController.dispose();
    _contentFocusNode.dispose();
    super.dispose();
  }

  Future<bool> _promptSaveIfChanged() async {
    final newTitle = _titleController.text.trim();
    final newContent = _noteContentController.text.trim();

    final changed =
        (newTitle != _originalTitle) || (newContent != _originalContent);

    if (!changed) {
      setState(() => _isEditing = false);
      return true;
    }

    if (_fileName == null) {
      await _saveNote();
      _originalTitle = _titleController.text; // Use updated title after save
      _originalContent = newContent;
      return true;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Save changes?'),
        content: const Text(
          'You have unsaved changes. Do you want to save them?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Discard'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await _saveNote();
      _originalTitle = _titleController.text;
      _originalContent = newContent;
      return true;
    } else {
      setState(() => _isEditing = false);
      return true;
    }
  }

  Future _saveNote() async {
    final text = _noteContentController.text.trim();
    if (text.isEmpty) return;

    String title = _titleController.text.trim();

    // Change 2: If title is empty, take the first line of the note
    if (title.isEmpty) {
      String firstLine = text.split('\n').first;
      // Limit title length to 30 chars for filename safety
      title = firstLine.length > 30 ? firstLine.substring(0, 30).trim() : firstLine;
      if (title.isEmpty) title = "Untitled Note";
      _titleController.text = title; // Update UI controller
    }

    String newFileName = title.toLowerCase().endsWith('.txt')
        ? title
        : '$title.txt';

    try {
      final isNew = (_fileName == null);

      if (_fileName != null && _fileName != newFileName) {
        final oldDoc = await _saf.child(widget.parentUri, [_fileName!]);
        if (oldDoc != null) {
          try {
            await _saf.rename(oldDoc.uri, false, newFileName);
          } catch (_) {
            await _safStream.writeFileBytes(
              widget.parentUri,
              newFileName,
              'text/plain',
              utf8.encode(text),
              overwrite: true,
            );
            try {
              await _saf.delete(oldDoc.uri, false);
            } catch (_) {}
          }
          _fileName = newFileName;
          await widget.onNoteSaved();
          setState(() {
            _isEditing = false;
            _isEdited = false;
          });
          Fluttertoast.showToast(msg: "Note updated ✅");
          return;
        }
      }

      _fileName = newFileName;
      await _safStream.writeFileBytes(
        widget.parentUri,
        _fileName!,
        'text/plain',
        utf8.encode(text),
        overwrite: true,
      );
      await widget.onNoteSaved();
      setState(() {
        _isEditing = false;
        _isEdited = false;
      });

      Fluttertoast.showToast(
        msg: isNew ? "Note saved ✅" : "Note updated ✅",
      );

      if (isNew) Navigator.pop(context);
    } catch (e) {
      Fluttertoast.showToast(msg: "Error saving note");
    }
  }

  Future<bool> _onWillPop() async {
    if (_isEditing) {
      bool shouldPop = await _promptSaveIfChanged();
      return shouldPop;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final isNewNote = (_fileName == null);
    final hasText = _noteContentController.text.trim().isNotEmpty;

    return WillPopScope(
      onWillPop: _onWillPop,
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        appBar: AppBar(
          backgroundColor: Colors.indigo.shade700,
          elevation: 6,
          title: Text(
            isNewNote
                ? '📝 Create New Note'
                : (_titleController.text.isNotEmpty
                ? _titleController.text
                : 'Untitled') +
                (_isEdited ? " *" : ""),
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
          ),
          actions: [
            if (_isEdited)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: Icon(Icons.circle, size: 10, color: Colors.red),
              ),
            IconButton(
              tooltip: 'Clear',
              icon: const Icon(Icons.clear),
              onPressed: hasText
                  ? () {
                _noteContentController.clear();
                Fluttertoast.showToast(msg: "Cleared Note");
                setState(() {
                  _isEdited = true;
                });
              }
                  : null,
            ),
            IconButton(
              tooltip: 'Save',
              icon: const Icon(Icons.save),
              onPressed: hasText ? _promptSaveIfChanged : null,
            ),
            if (!isNewNote) ...[
              IconButton(
                icon: const Icon(Icons.share),
                tooltip: 'Share Note',
                onPressed: hasText
                    ? () {
                  Share.share(
                    _noteContentController.text.trim(),
                    subject: _fileName,
                  );
                  Fluttertoast.showToast(msg: "Note shared");
                }
                    : null,
              ),
              IconButton(
                icon: const Icon(Icons.copy),
                tooltip: 'Copy Note Content',
                onPressed: hasText
                    ? () {
                  Clipboard.setData(
                    ClipboardData(
                      text: _noteContentController.text.trim(),
                    ),
                  );
                  Fluttertoast.showToast(msg: "Copied to clipboard");
                }
                    : null,
              ),
            ],
            PopupMenuButton<String>(
              tooltip: 'Font Size',
              icon: const Icon(Icons.more_vert),
              onSelected: (value) async {
                if (value == 'fontSize') {
                  final selected = await showDialog<int>(
                    context: context,
                    builder: (context) => SimpleDialog(
                      title: const Text('Select Font Size'),
                      children: List.generate(19, (i) {
                        final size = 12 + i;
                        final isSelected = size.toDouble() == _fontSize;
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
                                const SizedBox(width: 20), // reserve space for alignment
                              Text(
                                size.toString(),
                                style: TextStyle(
                                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ),
                  );

                  if (selected != null) {
                    await _saveFontSize(selected.toDouble());
                    setState(() {}); // refresh UI with new font size
                  }
                } else if (value == 'reset') {
                  await _resetFontSize();
                  setState(() {});
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem<String>(
                  value: 'fontSize',
                  child: Text('Select Font Size...'),
                ),
                const PopupMenuDivider(),
                const PopupMenuItem<String>(
                  value: 'reset',
                  child: Text('Reset to Default (20)'),
                ),
              ],
            )

          ],
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Expanded(
                  child: Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: _isEditing ? Colors.white : Colors.grey.shade50,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.indigo.shade100.withOpacity(0.4),
                          blurRadius: 12,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: _isEditing
                        ? Column(
                      children: [
                        TextField(
                          controller: _titleController,
                          decoration: const InputDecoration(
                            labelText: 'Note Title (filename)',
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 16,
                            ),
                            border: OutlineInputBorder(),
                          ),
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                          maxLines: 1,
                          autofocus: false, // Change 1: Disabled autofocus here
                          textInputAction: TextInputAction.next,
                          onSubmitted: (_) {
                            FocusScope.of(context).requestFocus(_contentFocusNode);
                          },
                        ),
                        const SizedBox(height: 12),
                        Expanded(
                          child: TextField(
                            controller: _noteContentController,
                            focusNode: _contentFocusNode,
                            autofocus: true, // Change 1: Enabled autofocus here
                            decoration: const InputDecoration(
                              labelText: 'Note Content',
                              alignLabelWithHint: true,
                              border: InputBorder.none,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 20,
                              ),
                            ),
                            maxLines: null,
                            textAlignVertical: TextAlignVertical.top,
                            keyboardType: TextInputType.multiline,
                            textInputAction: TextInputAction.newline,
                            onSubmitted: (_) async {
                              await _promptSaveIfChanged();
                              Fluttertoast.showToast(msg: "Note Saved ✅");
                            },
                            style: TextStyle(
                              fontSize: _fontSize,
                              height: 1.6,
                              color: Colors.black87,
                            ),
                          ),
                        ),
                      ],
                    )
                        : Scrollbar(
                      thumbVisibility: true,
                      child: SelectableLinkify(
                        text: _noteContentController.text,
                        onOpen: (link) async {
                          final uri = Uri.parse(link.url);
                          if (await canLaunchUrl(uri)) {
                            await launchUrl(
                              uri,
                              mode: LaunchMode.externalApplication,
                            );
                          } else {
                            debugPrint("Could not launch $uri");
                          }
                        },
                        style: TextStyle(
                          fontSize: _fontSize,
                          height: 1.8,
                          color: Colors.black87,
                        ),
                        linkStyle: const TextStyle(
                          color: Colors.blue,
                          decoration: TextDecoration.underline,
                        ),
                        options: const LinkifyOptions(
                          humanize: false,
                          defaultToHttps: true,
                        ),
                        linkifiers: const [
                          UrlLinkifier(),
                          EmailLinkifier(),
                          PhoneNumberLinkifier(),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        floatingActionButton: FloatingActionButton(
          onPressed: () async {
            if (_isEditing) {
              await _promptSaveIfChanged();
            } else {
              setState(() => _isEditing = true);
              Fluttertoast.showToast(msg: "Editing note");
              // Ensure focus moves to content when clicking the edit button
              Future.delayed(Duration.zero, () {
                FocusScope.of(context).requestFocus(_contentFocusNode);
              });
            }
          },
          child: Icon(
            _isEditing ? Icons.check : Icons.edit,
            color: Colors.white,
          ),
          backgroundColor: Colors.indigo.shade900,
        ),
      ),
    );
  }
}