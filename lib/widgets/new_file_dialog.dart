import 'package:flutter/material.dart';

class NewFileResult {
  final String name;
  final bool openInEditor;

  const NewFileResult({required this.name, required this.openInEditor});
}

class NewFileDialog extends StatefulWidget {
  const NewFileDialog({super.key});

  static Future<NewFileResult?> show(BuildContext context) {
    return showDialog<NewFileResult>(
      context: context,
      builder: (_) => const NewFileDialog(),
    );
  }

  @override
  State<NewFileDialog> createState() => _NewFileDialogState();
}

class _NewFileDialogState extends State<NewFileDialog> {
  final _controller = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _openInEditor = true;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String? _validate(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'File name cannot be empty';
    }
    if (value.contains('/') || value.contains('\\')) {
      return 'Name cannot contain / or \\';
    }
    if (value.contains('\x00') || value.trim() == '.' || value.trim() == '..') {
      return 'Invalid file name';
    }
    return null;
  }

  void _submit() {
    if (_formKey.currentState?.validate() ?? false) {
      Navigator.pop(
        context,
        NewFileResult(
          name: _controller.text.trim(),
          openInEditor: _openInEditor,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      icon: const Icon(Icons.note_add_outlined),
      title: const Text('New File'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _controller,
              autofocus: true,
              validator: _validate,
              decoration: const InputDecoration(
                labelText: 'File name',
                hintText: 'e.g. config.txt, notes.json',
              ),
              onFieldSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 10),
            CheckboxListTile(
              value: _openInEditor,
              onChanged: (v) => setState(() => _openInEditor = v ?? true),
              title: const Text('Open in text editor'),
              contentPadding: EdgeInsets.zero,
              dense: true,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Create')),
      ],
    );
  }
}
