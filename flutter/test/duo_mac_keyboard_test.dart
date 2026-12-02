import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/mobile/duo/mac_keyboard.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_test/flutter_test.dart';

/// Records each key as its modifier flags plus name, and ' down' / ' up' for
/// a held key.
class _Input extends Fake implements InputModel {
  final sent = <String>[];

  @override
  bool shift = false;
  @override
  bool ctrl = false;
  @override
  bool alt = false;
  @override
  bool command = false;
  @override
  bool keyboardInputAllowed = true;

  @override
  void inputKey(String name, {bool? down, bool? press}) {
    final held = press == false ? (down == true ? ' down' : ' up') : '';
    sent.add([
          if (shift) 'shift',
          if (ctrl) 'ctrl',
          if (alt) 'alt',
          if (command) 'cmd',
          name,
        ].join('+') +
        held);
  }
}

class _FFI extends Fake implements FFI {
  _FFI(this.inputModel);

  @override
  final InputModel inputModel;
}

void main() {
  group('MacModifiers', () {
    test('a tap latches for the next key only', () {
      final input = _Input();
      final modifiers = MacModifiers(input);
      modifiers.press(MacModifier.command);
      modifiers.release(MacModifier.command);
      expect(input.sent, ['cmd+Meta down', 'Meta up']);
      expect(modifiers.isLatched(MacModifier.command), isTrue);
      expect(input.command, isTrue);
      modifiers.used();
      expect(modifiers.isOn(MacModifier.command), isFalse);
      expect(input.command, isFalse);
    });

    test('a double tap locks until tapped again', () {
      final input = _Input();
      final modifiers = MacModifiers(input);
      for (var i = 0; i < 2; ++i) {
        modifiers.press(MacModifier.shift);
        modifiers.release(MacModifier.shift);
      }
      expect(modifiers.isLocked(MacModifier.shift), isTrue);
      modifiers.used();
      expect(input.shift, isTrue);
      modifiers.press(MacModifier.shift);
      modifiers.release(MacModifier.shift);
      expect(modifiers.isOn(MacModifier.shift), isFalse);
      expect(input.shift, isFalse);
    });

    test('holding makes a chord and stays down on the Mac', () {
      final input = _Input();
      final modifiers = MacModifiers(input);
      modifiers.press(MacModifier.command);
      for (var i = 0; i < 2; ++i) {
        input.inputKey('VK_TAB');
        modifiers.used();
      }
      modifiers.release(MacModifier.command);
      expect(
          input.sent, ['cmd+Meta down', 'cmd+VK_TAB', 'cmd+VK_TAB', 'Meta up']);
      expect(modifiers.isOn(MacModifier.command), isFalse);
    });

    test('releaseAll lifts held keys and clears flags', () {
      final input = _Input();
      final modifiers = MacModifiers(input);
      modifiers.press(MacModifier.option);
      modifiers.press(MacModifier.control);
      modifiers.release(MacModifier.control);
      modifiers.releaseAll();
      expect(input.sent.last, 'VK_MENU up');
      expect([input.shift, input.ctrl, input.alt, input.command],
          [false, false, false, false]);
    });
  });

  group('MacKeyboard', () {
    late _Input input;

    Future<void> pump(WidgetTester tester) async {
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
      input = _Input();
      final modifiers = MacModifiers(input);
      addTearDown(modifiers.dispose);
      await tester.binding.setSurfaceSize(const Size(669, 300));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: MacKeyboard(
            ffi: _FFI(input),
            modifiers: modifiers,
            onShowActions: () {},
            onShowOptions: () {},
          ),
        ),
      ));
    }

    testWidgets('types characters, shifted symbols and shortcuts',
        (tester) async {
      await pump(tester);
      await tester.tap(find.text('A'));
      await tester.tap(find.text('shift').first);
      await tester.tap(find.text('1'));
      await tester.tap(find.text('2'));
      await tester.tap(find.text('command').first);
      await tester.tap(find.text('shift').last);
      await tester.tap(find.text('Z'));
      expect(input.sent, [
        'a',
        'shift+VK_SHIFT down',
        'VK_SHIFT up',
        'shift+!',
        '2',
        'cmd+Meta down',
        'Meta up',
        'shift+cmd+VK_SHIFT down',
        'cmd+VK_SHIFT up',
        'shift+cmd+z',
      ]);
    });

    testWidgets('caps lock and fn change what keys send', (tester) async {
      await pump(tester);
      await tester.tap(find.text('caps lock'));
      await tester.tap(find.text('Q'));
      await tester.tap(find.text('fn'));
      await tester.tap(find.text('delete'));
      await tester.tap(find.text('delete'));
      await tester.tap(find.text('◀'));
      expect(input.sent, ['Q', 'VK_DELETE', 'VK_BACK', 'VK_LEFT']);
    });

    testWidgets('holding a key repeats it', (tester) async {
      await pump(tester);
      final gesture =
          await tester.startGesture(tester.getCenter(find.text('delete')));
      await tester.pump(const Duration(milliseconds: 650));
      await gesture.up();
      expect(input.sent.length, greaterThanOrEqualTo(4));
      expect(input.sent.toSet(), {'VK_BACK'});
    });

    testWidgets('holding command while tapping tab keeps command down',
        (tester) async {
      await pump(tester);
      final command = await tester
          .startGesture(tester.getCenter(find.text('command').first));
      await tester.tap(find.text('tab'));
      await tester.tap(find.text('tab'));
      await command.up();
      await tester.tap(find.text('S'));
      expect(input.sent, [
        'cmd+Meta down',
        'cmd+VK_TAB',
        'cmd+VK_TAB',
        'Meta up',
        's',
      ]);
    });
  });
}
