import 'package:flutter/material.dart';

class SyntaxTextEditingController extends TextEditingController {
  String extension;
  bool syntaxEnabled;
  bool isDark;

  String? _cachedText;
  String? _cachedExt;
  bool? _cachedIsDark;
  Color? _cachedBaseColor;
  double? _cachedFontSize;
  TextSpan? _cachedSpan;

  SyntaxTextEditingController({
    super.text,
    required this.extension,
    this.syntaxEnabled = true,
    this.isDark = false,
  });

  static const Set<String> _luaKeywords = {
    'and',
    'break',
    'do',
    'else',
    'elseif',
    'end',
    'for',
    'function',
    'goto',
    'if',
    'in',
    'local',
    'not',
    'or',
    'repeat',
    'return',
    'then',
    'until',
    'while',
  };

  static const Set<String> _cStyleKeywords = {
    'abstract',
    'as',
    'async',
    'await',
    'break',
    'case',
    'catch',
    'class',
    'const',
    'continue',
    'default',
    'def',
    'do',
    'elif',
    'else',
    'enum',
    'export',
    'extends',
    'final',
    'finally',
    'for',
    'from',
    'fun',
    'function',
    'if',
    'implements',
    'import',
    'in',
    'interface',
    'is',
    'let',
    'new',
    'override',
    'package',
    'private',
    'protected',
    'public',
    'return',
    'static',
    'super',
    'switch',
    'this',
    'throw',
    'try',
    'val',
    'var',
    'void',
    'while',
    'with',
  };

  static const Set<String> _literals = {
    'true',
    'false',
    'nil',
    'null',
    'None',
    'True',
    'False',
    'undefined',
    'self',
  };

  static final RegExp _tokenRegex = RegExp(
    r'--\[\[[\s\S]*?\]\]'
    r'|/\*[\s\S]*?\*/'
    r'|<!--[\s\S]*?-->'
    r'|--[^\n]*'
    r'|//[^\n]*'
    r'|#[^\n]*'
    r'|"(?:\\.|[^"\\])*"'
    r"|'(?:\\.|[^'\\])*'"
    r'|\b0[xX][0-9a-fA-F]+\b'
    r'|\b\d+(?:\.\d+)?\b'
    r'|\b[A-Za-z_][A-Za-z0-9_]*\b',
    multiLine: true,
  );

  bool _isKeyword(String word) {
    final ext = extension.toLowerCase();
    if (ext == 'lua') return _luaKeywords.contains(word);
    if (ext == 'json') return false;
    return _cStyleKeywords.contains(word) || _luaKeywords.contains(word);
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (!syntaxEnabled || text.isEmpty || text.length > 1500000) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }

    if (_cachedSpan != null &&
        _cachedText == text &&
        _cachedExt == extension &&
        _cachedIsDark == isDark &&
        _cachedBaseColor == style?.color &&
        _cachedFontSize == style?.fontSize) {
      return _cachedSpan!;
    }

    final commentColor = isDark
        ? const Color(0xFF7D8590)
        : const Color(0xFF757575);
    final stringColor = isDark
        ? const Color(0xFF7EE787)
        : const Color(0xFF2E7D32);
    final keywordColor = isDark
        ? const Color(0xFFD2A8FF)
        : const Color(0xFF827717);
    final literalColor = isDark
        ? const Color(0xFF79C0FF)
        : const Color(0xFF6A1B9A);
    final numberColor = isDark
        ? const Color(0xFFFFA657)
        : const Color(0xFFD84315);

    final ext = extension.toLowerCase();
    final isXml = ext == 'xml' || ext == 'html' || ext == 'svg';

    final spans = <TextSpan>[];
    int currentIndex = 0;

    for (final match in _tokenRegex.allMatches(text)) {
      if (match.start > currentIndex) {
        spans.add(
          TextSpan(
            text: text.substring(currentIndex, match.start),
            style: style,
          ),
        );
      }

      final token = match.group(0)!;
      TextStyle? tokenStyle = style;

      if (token.startsWith('--') ||
          token.startsWith('//') ||
          token.startsWith('/*') ||
          token.startsWith('<!--') ||
          (!isXml && token.startsWith('#'))) {
        tokenStyle = style?.copyWith(color: commentColor);
      } else if (token.startsWith('"') || token.startsWith("'")) {
        tokenStyle = style?.copyWith(color: stringColor);
      } else if (_literals.contains(token)) {
        tokenStyle = style?.copyWith(
          color: literalColor,
          fontWeight: FontWeight.w600,
        );
      } else if (_isKeyword(token)) {
        tokenStyle = style?.copyWith(
          color: keywordColor,
          fontWeight: FontWeight.w600,
        );
      } else if (token.codeUnitAt(0) >= 48 && token.codeUnitAt(0) <= 57) {
        tokenStyle = style?.copyWith(color: numberColor);
      }

      spans.add(TextSpan(text: token, style: tokenStyle));
      currentIndex = match.end;
    }

    if (currentIndex < text.length) {
      spans.add(TextSpan(text: text.substring(currentIndex), style: style));
    }

    final result = TextSpan(style: style, children: spans);
    _cachedText = text;
    _cachedExt = extension;
    _cachedIsDark = isDark;
    _cachedBaseColor = style?.color;
    _cachedFontSize = style?.fontSize;
    _cachedSpan = result;
    return result;
  }
}
