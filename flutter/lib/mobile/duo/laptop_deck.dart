import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../models/model.dart';
import 'laptop_mode.dart';
import 'mac_keyboard.dart';
import 'trackpad.dart';

/// The bottom half in laptop mode: a Mac keyboard with the trackpad below it,
/// or beside it when the deck is too short.
class LaptopDeck extends StatefulWidget {
  const LaptopDeck({
    super.key,
    required this.ffi,
    required this.onShowActions,
    required this.onShowOptions,
  });

  final FFI ffi;
  final VoidCallback onShowActions;
  final VoidCallback onShowOptions;

  @override
  State<LaptopDeck> createState() => _LaptopDeckState();
}

class _LaptopDeckState extends State<LaptopDeck> {
  static const _kGap = 8.0;
  static const _kMinTrackpadHeight = 96.0;

  late final _modifiers = MacModifiers(widget.ffi.inputModel);

  @override
  void dispose() {
    _modifiers.releaseAll();
    _modifiers.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MacKeyboard(
      ffi: widget.ffi,
      modifiers: _modifiers,
      onShowActions: widget.onShowActions,
      onShowOptions: widget.onShowOptions,
    );
    final trackpad = Trackpad(ffi: widget.ffi, modifiers: _modifiers);
    return Container(
      color: const Color(0xFF1C1C1E),
      padding: const EdgeInsets.all(6),
      child: LayoutBuilder(builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        final keyboardHeight = min(MacKeyboard.idealHeight(width),
            height - _kGap - _kMinTrackpadHeight);
        final Widget deck;
        if (keyboardHeight >= MacKeyboard.idealHeight(width) * 0.75) {
          deck = Column(children: [
            SizedBox(height: keyboardHeight, child: keyboard),
            const SizedBox(height: _kGap),
            Expanded(
              child: Center(
                // Not full width: a thumb resting at the edge would turn
                // one-finger moves and clicks into two-finger scrolls and
                // right-clicks.
                child: FractionallySizedBox(widthFactor: 0.75, child: trackpad),
              ),
            ),
          ]);
        } else {
          deck = Row(children: [
            Expanded(flex: 72, child: keyboard),
            const SizedBox(width: _kGap),
            Expanded(flex: 28, child: trackpad),
          ]);
        }
        if (kReleaseMode) return deck;
        return Stack(children: [
          deck,
          Positioned(
            left: 0,
            bottom: 0,
            child: IgnorePointer(
              child: Obx(() => Text(LaptopMode.instance.debugLabel,
                  style: const TextStyle(color: Colors.white54, fontSize: 10))),
            ),
          ),
        ]);
      }),
    );
  }
}
