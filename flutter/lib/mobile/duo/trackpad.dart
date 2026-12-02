import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../consts.dart';
import '../../models/input_model.dart';
import '../../models/model.dart';
import 'mac_keyboard.dart';

/// A Mac-style trackpad. One finger moves the pointer, a tap clicks, a
/// two-finger tap right-clicks, tap then drag drags, two fingers scroll, and a
/// three-finger swipe sends the default Mission Control shortcuts.
///
/// It reads raw pointers itself instead of using RawTouchGestureDetectorRegion,
/// where two fingers zoom the canvas and three fingers scroll.
class Trackpad extends StatefulWidget {
  const Trackpad({super.key, required this.ffi, required this.modifiers});

  final FFI ffi;
  final MacModifiers modifiers;

  @override
  State<Trackpad> createState() => _TrackpadState();
}

class _TrackpadState extends State<Trackpad> {
  // Travel per finger, in logical pixels, that still counts as a tap.
  static const _kTapSlop = 8.0;
  static const _kTapTimeout = Duration(milliseconds: 300);
  // A touch this soon after a tap drags instead of moving.
  static const _kTapDragWindow = Duration(milliseconds: 350);
  static const _kSwipeDistance = 50.0;

  final _fingers = <int, Offset>{};
  int _maxFingers = 0;
  double _travel = 0;
  Duration _downAt = Duration.zero;
  Duration? _lastMoveAt;
  Duration? _lastTapAt;
  bool _tapDrag = false;
  bool _moving = false;
  bool _dragging = false;
  bool _scrolling = false;
  Offset _scrollPan = Offset.zero;
  Offset _swipe = Offset.zero;
  bool _swiped = false;

  FFI get ffi => widget.ffi;
  InputModel get input => ffi.inputModel;

  void _onDown(PointerDownEvent e) {
    if (_fingers.isEmpty) {
      _maxFingers = 0;
      _travel = 0;
      _downAt = e.timeStamp;
      _lastMoveAt = null;
      _moving = _dragging = _scrolling = _swiped = false;
      _scrollPan = Offset.zero;
      _swipe = Offset.zero;
      final lastTap = _lastTapAt;
      _tapDrag = lastTap != null && e.timeStamp - lastTap < _kTapDragWindow;
    }
    _fingers[e.pointer] = e.localPosition;
    _maxFingers = max(_maxFingers, _fingers.length);
  }

  void _onMove(PointerMoveEvent e) {
    final last = _fingers[e.pointer];
    if (last == null) return;
    final delta = e.localPosition - last;
    _fingers[e.pointer] = e.localPosition;
    _travel += delta.distance;
    if (_dragging || _maxFingers == 1) {
      if (!_moving && _travel > _kTapSlop) {
        _moving = true;
        if (_tapDrag) {
          _dragging = true;
          input.sendMouse('down', MouseButtons.left);
        }
      }
      if (_moving) _moveCursor(delta, e.timeStamp);
    } else if (_maxFingers == 2 && _fingers.length == 2) {
      // Each finger reports its own moves; the pair moves by half of each.
      _scroll(delta / 2);
    } else if (_fingers.length == 3 && !_swiped) {
      _swipe += delta / 3;
      if (_swipe.distance > _kSwipeDistance) {
        _swiped = true;
        _sendSwipe(_swipe);
      }
    }
  }

  void _onUp(PointerEvent e) {
    if (_fingers.remove(e.pointer) == null || _fingers.isNotEmpty) return;
    if (_dragging) {
      input.sendMouse('up', MouseButtons.left);
      widget.modifiers.used();
    } else if (_scrolling) {
      input.onPointerPanZoomEnd(const PointerPanZoomEndEvent());
    } else if (e is! PointerCancelEvent &&
        !_moving &&
        !_swiped &&
        e.timeStamp - _downAt < _kTapTimeout &&
        _travel <= _kTapSlop * _maxFingers) {
      if (_maxFingers == 1) {
        input.tap(MouseButtons.left);
        _lastTapAt = e.timeStamp;
        widget.modifiers.used();
        return;
      }
      if (_maxFingers == 2) {
        input.tap(MouseButtons.right);
        widget.modifiers.used();
      }
    }
    _lastTapAt = null;
  }

  void _moveCursor(Offset delta, Duration at) {
    final last = _lastMoveAt;
    _lastMoveAt = at;
    final ms =
        last == null ? 16.0 : max(1.0, (at - last).inMicroseconds / 1000);
    // Faster finger movement moves the pointer further, like macOS.
    final gain = (0.8 + 1.4 * delta.distance / ms).clamp(1.0, 4.0) *
        input.trackpadSpeed /
        kDefaultTrackpadSpeed;
    final d = delta * gain;
    if (input.relativeMouseMode.value) {
      input.sendMobileRelativeMouseMove(d.dx, d.dy);
    } else {
      ffi.cursorModel.updatePan(d, Offset.zero, false);
    }
  }

  /// Scrolls through the same path as a physical trackpad, so it is smooth
  /// and keeps the fling.
  void _scroll(Offset delta) {
    if (!_scrolling) {
      if (_travel < _kTapSlop) return;
      _scrolling = true;
      input.onPointerPanZoomStart(const PointerPanZoomStartEvent());
    }
    _scrollPan += delta;
    input.onPointerPanZoomUpdate(
        PointerPanZoomUpdateEvent(pan: _scrollPan, panDelta: delta));
  }

  /// The default macOS shortcuts for Mission Control, App Exposé and moving
  /// between spaces. They must be on in the Mac's keyboard shortcut settings.
  void _sendSwipe(Offset d) {
    final String key;
    if (d.dx.abs() > d.dy.abs()) {
      key = d.dx < 0 ? 'VK_RIGHT' : 'VK_LEFT';
    } else {
      key = d.dy < 0 ? 'VK_UP' : 'VK_DOWN';
    }
    final old = input.ctrl;
    input.ctrl = true;
    input.inputKey(key);
    input.ctrl = old;
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _onDown,
      onPointerMove: _onMove,
      onPointerUp: _onUp,
      onPointerCancel: _onUp,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xFF2C2C2E),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFF3A3A3C)),
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}
