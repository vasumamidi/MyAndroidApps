import 'package:flutter/material.dart';

Future<bool> showPinDialog(BuildContext context, String uri, String correctPin) async {
  final controller = TextEditingController();
  bool unlocked = false;

  await showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      title: const Text('Enter PIN to unlock'),
      content: TextField(
        controller: controller,
        obscureText: true,
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(hintText: 'PIN'),
      ),
      actions: [
        TextButton(
          onPressed: () {
            if (controller.text == correctPin) {
              unlocked = true;
              Navigator.of(context).pop();
            } else {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Incorrect PIN')),
              );
            }
          },
          child: const Text('Unlock'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ],
    ),
  );

  return unlocked;
}
