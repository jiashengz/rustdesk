import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../consts.dart';
import '../../models/input_model.dart';
import '../../models/model.dart';
import '../../models/platform_model.dart';

enum MacModifier { shift, control, option, command, fn }

enum _Latch { off, latched, locked }

/// Modifier state of the on-screen Mac keyboard, shared with the trackpad so a
/// latched ⌘ also applies to the next click.
///
/// A tap latches a modifier for the next key or click, a second tap soon after
/// locks it, and holding it while pressing other keys makes a chord. A held
/// modifier is also down on the Mac, so ⌘ stays down across several Tabs in the
/// app switcher. fn and caps lock only change what this keyboard sends.
class MacModifiers extends ChangeNotifier {
  MacModifiers(this.inputModel);

  final InputModel inputModel;
  static const _kDoubleTap = Duration(milliseconds: 400);
  static const _keyNames = {
    MacModifier.shift: 'VK_SHIFT',
    MacModifier.control: 'VK_CONTROL',
    MacModifier.option: 'VK_MENU',
    MacModifier.command: 'Meta',
  };

  final _latch = {for (final m in MacModifier.values) m: _Latch.off};
  final _latchedAt = <MacModifier, DateTime>{};
  final _held = <MacModifier>{};
  final _chorded = <MacModifier>{};
  bool _capsLock = false;

  bool isOn(MacModifier m) => _held.contains(m) || _latch[m] != _Latch.off;
  bool isLatched(MacModifier m) => _latch[m] == _Latch.latched;
  bool isLocked(MacModifier m) => _latch[m] == _Latch.locked;
  bool get capsLock => _capsLock;

  /// ⌃ and ⌘ turn a character into a shortcut on the Mac.
  bool get hotkey => isOn(MacModifier.control) || isOn(MacModifier.command);

  void press(MacModifier m) {
    if (!_held.add(m)) return;
    _chorded.remove(m);
    _sendKey(m, true);
    _sync();
  }

  void release(MacModifier m) {
    if (!_held.remove(m)) return;
    final chorded = _chorded.remove(m);
    _sendKey(m, false);
    if (chorded) {
      _latch[m] = _Latch.off;
    } else {
      _tap(m);
    }
    _sync();
  }

  void toggleCapsLock() {
    _capsLock = !_capsLock;
    notifyListeners();
  }

  /// Call after a non-modifier key or a click: held modifiers become chords
  /// and latched ones are used up.
  void used() {
    _chorded.addAll(_held);
    var changed = false;
    for (final m in MacModifier.values) {
      if (_latch[m] == _Latch.latched) {
        _latch[m] = _Latch.off;
        changed = true;
      }
    }
    if (changed) _sync();
  }

  /// Lifts everything held on the Mac and clears this keyboard's modifiers.
  void releaseAll() {
    _latch.updateAll((_, __) => _Latch.off);
    _chorded.clear();
    _capsLock = false;
    for (final m in _held.toList()) {
      _held.remove(m);
      _sendKey(m, false);
    }
    inputModel.shift =
        inputModel.ctrl = inputModel.alt = inputModel.command = false;
  }

  void _tap(MacModifier m) {
    final now = DateTime.now();
    switch (_latch[m]!) {
      case _Latch.off:
        _latch[m] = _Latch.latched;
        _latchedAt[m] = now;
      case _Latch.latched:
        final at = _latchedAt[m];
        _latch[m] = at != null && now.difference(at) < _kDoubleTap
            ? _Latch.locked
            : _Latch.off;
      case _Latch.locked:
        _latch[m] = _Latch.off;
    }
  }

  /// Sends [m] down or up on the Mac, with its own flag matching [down] so a
  /// latch doesn't keep it pressed there.
  void _sendKey(MacModifier m, bool down) {
    final name = _keyNames[m];
    if (name == null) return;
    _setFlags(override: m, value: down);
    inputModel.inputKey(name, down: down, press: false);
  }

  void _setFlags({MacModifier? override, bool value = false}) {
    bool on(MacModifier m) => m == override ? value : isOn(m);
    inputModel.shift = on(MacModifier.shift);
    inputModel.ctrl = on(MacModifier.control);
    inputModel.alt = on(MacModifier.option);
    inputModel.command = on(MacModifier.command);
  }

  void _sync() {
    _setFlags();
    notifyListeners();
  }
}

enum _Action { showActions, showOptions, capsLock }

class _Key {
  const _Key(
    this.width, {
    this.label,
    this.sub,
    this.char,
    this.shiftChar,
    this.vk,
    this.fnVk,
    this.modifier,
    this.action,
    this.icon,
    this.repeat = false,
  });

  /// Width in key units; a row is 14.5 units wide.
  final double width;
  final String? label;

  /// Small second label: the shifted symbol or the modifier's name.
  final String? sub;
  final String? char;
  final String? shiftChar;
  final String? vk;

  /// What to send instead of [vk] while fn is on.
  final String? fnVk;
  final MacModifier? modifier;
  final _Action? action;
  final IconData? icon;
  final bool repeat;

  bool get isLetter => char != null && char!.toUpperCase() != char;
}

_Key _char(String char, String shiftChar) => _Key(1,
    label: char,
    sub: shiftChar,
    char: char,
    shiftChar: shiftChar,
    repeat: true);

_Key _letter(String char) =>
    _Key(1, label: char.toUpperCase(), char: char, repeat: true);

/// MacBook US ANSI layout. The arrow keys are built separately.
final _rows = <List<_Key>>[
  [
    const _Key(1.25, label: 'esc', vk: 'VK_ESCAPE'),
    for (var i = 1; i <= 12; ++i) _Key(1, label: 'F$i', vk: 'VK_F$i'),
    const _Key(0.625, icon: Icons.tv, action: _Action.showOptions),
    const _Key(0.625, icon: Icons.more_horiz, action: _Action.showActions),
  ],
  [
    _char('`', '~'),
    for (final pair in const [
      '1!',
      '2@',
      '3#',
      '4\$',
      '5%',
      '6^',
      '7&',
      '8*',
      '9(',
      '0)',
      '-_',
      '=+'
    ])
      _char(pair[0], pair[1]),
    const _Key(1.5,
        label: '⌫',
        sub: 'delete',
        vk: 'VK_BACK',
        fnVk: 'VK_DELETE',
        repeat: true),
  ],
  [
    const _Key(1.5, label: '⇥', sub: 'tab', vk: 'VK_TAB'),
    for (final c in 'qwertyuiop'.split('')) _letter(c),
    _char('[', '{'),
    _char(']', '}'),
    _char('\\', '|'),
  ],
  [
    const _Key(1.75, label: '⇪', sub: 'caps lock', action: _Action.capsLock),
    for (final c in 'asdfghjkl'.split('')) _letter(c),
    _char(';', ':'),
    _char("'", '"'),
    // An icon: iOS draws ↩ as an emoji.
    const _Key(1.75,
        icon: Icons.keyboard_return, sub: 'return', vk: 'VK_RETURN'),
  ],
  [
    const _Key(2.25, label: '⇧', sub: 'shift', modifier: MacModifier.shift),
    for (final c in 'zxcvbnm'.split('')) _letter(c),
    _char(',', '<'),
    _char('.', '>'),
    _char('/', '?'),
    const _Key(2.25, label: '⇧', sub: 'shift', modifier: MacModifier.shift),
  ],
  [
    const _Key(1, label: 'fn', modifier: MacModifier.fn),
    const _Key(1, label: '⌃', sub: 'control', modifier: MacModifier.control),
    const _Key(1, label: '⌥', sub: 'option', modifier: MacModifier.option),
    const _Key(1.25, label: '⌘', sub: 'command', modifier: MacModifier.command),
    const _Key(5, vk: 'VK_SPACE', repeat: true),
    const _Key(1.25, label: '⌘', sub: 'command', modifier: MacModifier.command),
    const _Key(1, label: '⌥', sub: 'option', modifier: MacModifier.option),
  ],
];

const _arrowLeft =
    _Key(1, label: '◀', vk: 'VK_LEFT', fnVk: 'VK_HOME', repeat: true);
const _arrowUp =
    _Key(1, label: '▲', vk: 'VK_UP', fnVk: 'VK_PRIOR', repeat: true);
const _arrowDown =
    _Key(1, label: '▼', vk: 'VK_DOWN', fnVk: 'VK_NEXT', repeat: true);
const _arrowRight =
    _Key(1, label: '▶', vk: 'VK_RIGHT', fnVk: 'VK_END', repeat: true);

const _physicalModifiers = {
  MacModifier.shift: PhysicalKeyboardKey.shiftLeft,
  MacModifier.control: PhysicalKeyboardKey.controlLeft,
  MacModifier.option: PhysicalKeyboardKey.altLeft,
  MacModifier.command: PhysicalKeyboardKey.metaLeft,
};

const _physicalArrows = {
  'VK_LEFT': PhysicalKeyboardKey.arrowLeft,
  'VK_RIGHT': PhysicalKeyboardKey.arrowRight,
  'VK_UP': PhysicalKeyboardKey.arrowUp,
  'VK_DOWN': PhysicalKeyboardKey.arrowDown,
};

/// Sends the arrow key [vk] with [mods] as physical key presses, like a Mac
/// keyboard. ⌃ plus an arrow (Mission Control, Spaces) only works this way:
/// the Mac's RustDesk sends `inputKey` arrows without the fn flag that macOS
/// expects on them, so those shortcuts never match.
Future<void> sendPhysicalArrow(
    FFI ffi, String vk, Iterable<MacModifier> mods) async {
  final arrow = _physicalArrows[vk];
  if (arrow == null || !ffi.inputModel.keyboardPerm) return;
  final sessionId = ffi.sessionId;
  // Physical keys only go out as such in map mode. On iOS the mode is used for
  // nothing else but a hardware keyboard, which the stock app also maps.
  if (await bind.sessionGetKeyboardMode(sessionId: sessionId) != kKeyMapMode) {
    await bind.sessionSetKeyboardMode(sessionId: sessionId, value: kKeyMapMode);
  }
  final keys = [
    for (final m in mods)
      if (_physicalModifiers[m] != null) _physicalModifiers[m]!,
    arrow,
  ];
  Future<void> send(PhysicalKeyboardKey key, bool down) =>
      bind.sessionHandleFlutterKeyEvent(
          sessionId: sessionId,
          character: '',
          usbHid: key.usbHidUsage & 0xFFFF,
          lockModes: 0,
          downOrUp: down);
  for (final key in keys) {
    await send(key, true);
  }
  for (final key in keys.reversed) {
    await send(key, false);
  }
}

const _kRowUnits = 14.5;
const _kFnRowHeight = 0.62;
const _kKeyColor = Color(0xFF2C2C2E);
const _kKeyPressedColor = Color(0xFF5A5A5E);
const _kLabelColor = Color(0xFFE5E5EA);
const _kAccent = Color(0xFF0A84FF);

/// A MacBook keyboard that sends keys through [FFI.inputModel].
class MacKeyboard extends StatelessWidget {
  const MacKeyboard({
    super.key,
    required this.ffi,
    required this.modifiers,
    required this.onShowActions,
    required this.onShowOptions,
  });

  final FFI ffi;
  final MacModifiers modifiers;
  final VoidCallback onShowActions;
  final VoidCallback onShowOptions;

  /// The height at which keys are square for [width].
  static double idealHeight(double width) =>
      width / _kRowUnits * (_rows.length - 1 + _kFnRowHeight);

  void _type(_Key key, {bool repeat = false}) {
    final input = ffi.inputModel;
    if (!input.keyboardInputAllowed) return;
    final char = key.char;
    final String name;
    if (char == null) {
      name = (modifiers.isOn(MacModifier.fn) ? key.fnVk : null) ?? key.vk!;
      if (modifiers.isOn(MacModifier.control) &&
          _physicalArrows.containsKey(name)) {
        // One Space or Mission Control step per press, as on a Mac.
        if (repeat) return;
        sendPhysicalArrow(ffi, name,
            MacModifier.values.where((m) => modifiers.isOn(m)).toList());
        modifiers.used();
        return;
      }
    } else if (modifiers.hotkey) {
      // Shortcuts go out as the unshifted key; the Mac applies the modifiers.
      name = char;
    } else if (key.isLetter) {
      name = modifiers.isOn(MacModifier.shift) != modifiers.capsLock
          ? char.toUpperCase()
          : char;
    } else {
      name = modifiers.isOn(MacModifier.shift) ? key.shiftChar! : char;
    }
    input.inputKey(name);
    modifiers.used();
  }

  void _down(_Key key) {
    final modifier = key.modifier;
    if (modifier != null) {
      modifiers.press(modifier);
    } else if (key.action == _Action.capsLock) {
      modifiers.toggleCapsLock();
    } else if (key.action == null) {
      _type(key);
    }
  }

  void _up(_Key key, {required bool cancelled}) {
    final modifier = key.modifier;
    if (modifier != null) {
      modifiers.release(modifier);
    } else if (cancelled) {
      return;
    } else if (key.action == _Action.showActions) {
      onShowActions();
    } else if (key.action == _Action.showOptions) {
      onShowOptions();
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final unit = constraints.maxWidth / _kRowUnits;
      final rowHeight =
          min(unit, constraints.maxHeight / (_rows.length - 1 + _kFnRowHeight));
      final gap = max(2.0, unit * 0.08);
      Widget key(_Key k, double height) => _KeyButton(
            data: k,
            width: unit * k.width,
            height: height,
            gap: gap,
            unit: unit,
            modifiers: modifiers,
            onDown: () => _down(k),
            onUp: (cancelled) => _up(k, cancelled: cancelled),
            onRepeat: () => _type(k, repeat: true),
          );
      final rows = <Widget>[];
      for (var i = 0; i < _rows.length; ++i) {
        final height = rowHeight * (i == 0 ? _kFnRowHeight : 1);
        final keys = _rows[i].map((k) => key(k, height)).toList();
        if (i == _rows.length - 1) {
          // Inverted-T arrows: ▲ and ▼ share the middle column.
          keys.addAll([
            key(_arrowLeft, height),
            Column(children: [
              key(_arrowUp, height / 2),
              key(_arrowDown, height / 2)
            ]),
            key(_arrowRight, height),
          ]);
        }
        rows.add(Row(mainAxisSize: MainAxisSize.min, children: keys));
      }
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: rows),
      );
    });
  }
}

class _KeyButton extends StatefulWidget {
  const _KeyButton({
    required this.data,
    required this.width,
    required this.height,
    required this.gap,
    required this.unit,
    required this.modifiers,
    required this.onDown,
    required this.onUp,
    required this.onRepeat,
  });

  final _Key data;
  final double width;
  final double height;
  final double gap;
  final double unit;
  final MacModifiers modifiers;
  final VoidCallback onDown;

  /// Called with true when the touch was cancelled rather than lifted.
  final void Function(bool cancelled) onUp;
  final VoidCallback onRepeat;

  @override
  State<_KeyButton> createState() => _KeyButtonState();
}

class _KeyButtonState extends State<_KeyButton> {
  static const _kRepeatDelay = Duration(milliseconds: 400);
  static const _kRepeatInterval = Duration(milliseconds: 60);

  int? _pointer;
  Timer? _repeat;

  void _onDown(PointerDownEvent e) {
    if (_pointer != null) return;
    setState(() => _pointer = e.pointer);
    HapticFeedback.selectionClick();
    widget.onDown();
    if (widget.data.repeat) {
      _repeat = Timer(_kRepeatDelay, () {
        _repeat = Timer.periodic(_kRepeatInterval, (_) => widget.onRepeat());
      });
    }
  }

  void _onUp(PointerEvent e) {
    if (e.pointer != _pointer) return;
    _repeat?.cancel();
    _repeat = null;
    setState(() => _pointer = null);
    widget.onUp(e is PointerCancelEvent);
  }

  @override
  void dispose() {
    _repeat?.cancel();
    if (_pointer != null) widget.onUp(true);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.data;
    final unit = widget.unit;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _onDown,
      onPointerUp: _onUp,
      onPointerCancel: _onUp,
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: Padding(
          padding: EdgeInsets.all(widget.gap / 2),
          child: ListenableBuilder(
            listenable: widget.modifiers,
            builder: (context, _) {
              final m = k.modifier;
              final locked = m != null && widget.modifiers.isLocked(m) ||
                  k.action == _Action.capsLock && widget.modifiers.capsLock;
              final latched = m != null && widget.modifiers.isLatched(m);
              return DecoratedBox(
                decoration: BoxDecoration(
                  color: _pointer != null
                      ? _kKeyPressedColor
                      : locked
                          ? _kAccent.withOpacity(0.45)
                          : _kKeyColor,
                  borderRadius: BorderRadius.circular(unit * 0.12),
                  border:
                      latched ? Border.all(color: _kAccent, width: 2) : null,
                ),
                child: _label(k, unit),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _label(_Key k, double unit) {
    final label = k.label;
    final Widget main;
    if (k.icon != null) {
      main = Icon(k.icon, size: unit * 0.34, color: _kLabelColor);
      if (k.sub == null) return main;
    } else if (label != null) {
      main = Text(label,
          maxLines: 1,
          style: TextStyle(
              color: _kLabelColor,
              fontSize: unit * (label.length > 2 ? 0.26 : 0.36),
              height: 1.1));
    } else {
      return const SizedBox.shrink();
    }
    final sub = k.sub;
    if (sub == null) {
      return Center(child: FittedBox(fit: BoxFit.scaleDown, child: main));
    }
    final small = Text(sub,
        maxLines: 1,
        overflow: TextOverflow.clip,
        style: TextStyle(
            color: _kLabelColor.withOpacity(0.75),
            fontSize: unit * (sub.length > 1 ? 0.2 : 0.3),
            height: 1.1));
    // Symbols on top like a Mac; names under the symbol.
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: k.char != null ? [small, main] : [main, small],
        ),
      ),
    );
  }
}
