// The pieces of a block of code (CodeSyntax.tokens): neighbors of one kind
// are one piece, and a long text takes time in proportion to its length.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:spring_boot_starter_flutter/spring_boot_starter_flutter.dart';

final _syntax = CodeSyntax(
  keywords: {'final', 'class'},
  types: RegExp(r'^[A-Z]\w*$'),
  rules: [
    CodeRule(RegExp('//[^\n]*'), CodeTokenKind.comment),
    CodeRule(RegExp(r'[A-Za-z_]\w*'), CodeTokenKind.plain, word: true),
    CodeRule(RegExp(r'[{}();,]'), CodeTokenKind.punctuation),
  ],
);

int _fastest(String code) => [
  for (var run = 0; run < 3; run++) _timeOf(code),
].reduce(min);

int _timeOf(String code) {
  final watch = Stopwatch()..start();
  _syntax.tokens(code);
  return watch.elapsedMicroseconds;
}

void main() {
  test('plain words and what no rule matches are one piece', () {
    expect(_syntax.tokens('a = b + c;'), [
      (text: 'a = b + c', kind: CodeTokenKind.plain),
      (text: ';', kind: CodeTokenKind.punctuation),
    ]);
  });

  test('neighboring matches of one kind are one piece', () {
    expect(_syntax.tokens('class Box(final int size) {} // a'), [
      (text: 'class', kind: CodeTokenKind.keyword),
      (text: ' ', kind: CodeTokenKind.plain),
      (text: 'Box', kind: CodeTokenKind.type),
      (text: '(', kind: CodeTokenKind.punctuation),
      (text: 'final', kind: CodeTokenKind.keyword),
      (text: ' int size', kind: CodeTokenKind.plain),
      (text: ')', kind: CodeTokenKind.punctuation),
      (text: ' ', kind: CodeTokenKind.plain),
      (text: '{}', kind: CodeTokenKind.punctuation),
      (text: ' ', kind: CodeTokenKind.plain),
      (text: '// a', kind: CodeTokenKind.comment),
    ]);
  });

  test('no code has no pieces', () {
    expect(_syntax.tokens(''), isEmpty);
  });

  test('eight times the text takes about eight times the time', () {
    final words = 'some plain words ' * 2000;
    _fastest(words);
    final short = _fastest(words);
    final long = _fastest(words * 8);
    expect(long / short, lessThan(24));
  });
}
