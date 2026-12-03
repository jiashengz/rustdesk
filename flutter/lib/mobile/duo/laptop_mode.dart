import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../common.dart';
import '../../common/widgets/toolbar.dart';
import '../../consts.dart';
import '../../models/model.dart';
import '../../models/platform_model.dart';
import 'laptop_deck.dart';

/// The user's choice in the remote page's action menu.
enum LaptopModeSetting { auto, on, off }

/// iPhone Duo laptop mode. When the device is half folded with the hinge
/// running across the screen, the remote screen goes above the fold and a Mac
/// keyboard and trackpad below it.
///
/// Hinge and division data come from `DuoFoldBridge.swift` in the iOS Runner.
class LaptopMode with WidgetsBindingObserver {
  LaptopMode._();
  static final instance = LaptopMode._();

  static const _channel = MethodChannel('rustdesk/duo_fold');
  static const _kSettingOption = 'duo-laptop-mode';

  // Hinge angles in degrees: laptop mode starts inside the enter range and
  // only ends outside the wider keep range, so small movements while typing
  // don't toggle it.
  static const _kEnterMinAngle = 30.0;
  static const _kEnterMaxAngle = 150.0;
  static const _kKeepMinAngle = 20.0;
  static const _kKeepMaxAngle = 165.0;
  // Hinge updates stream in while folding; switch once they settle.
  static const _kSettleDelay = Duration(milliseconds: 300);

  static const kHingeUnknown = 0;
  static const kHingeClosed = 1;
  static const kHingePartiallyOpen = 2;
  static const kHingeFullyOpen = 3;

  final setting = LaptopModeSetting.auto.obs;
  final hingeAvailable = false.obs;
  final hingeStatus = kHingeUnknown.obs;
  final hingeAngle = 0.0.obs;

  /// The horizontal division in window coordinates, margins included.
  final division = Rx<Rect?>(null);

  /// Whether the split layout is shown.
  final active = false.obs;

  /// Window y where the remote screen ends and where the deck begins.
  final splitTop = 0.0.obs;
  final splitBottom = 0.0.obs;

  FFI? _ffi;
  void Function(bool active)? _onChanged;
  Timer? _settleTimer;
  Timer? _metricsTimer;
  String? _viewStyleBeforeLaptop;

  /// Starts following the hinge for the session in [ffi].
  /// [onChanged] runs after the layout switches.
  void start(FFI ffi, {void Function(bool active)? onChanged}) {
    _ffi = ffi;
    _onChanged = onChanged;
    final saved = bind.mainGetLocalOption(key: _kSettingOption);
    setting.value = LaptopModeSetting.values.firstWhere((e) => e.name == saved,
        orElse: () => LaptopModeSetting.auto);
    WidgetsBinding.instance.addObserver(this);
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onChanged') _onFoldState(call.arguments);
    });
    _refresh();
  }

  void stop() {
    WidgetsBinding.instance.removeObserver(this);
    _channel.setMethodCallHandler(null);
    _settleTimer?.cancel();
    _metricsTimer?.cancel();
    final ffi = _ffi;
    if (ffi != null) {
      ffi.canvasModel.laptopDeckInset = 0;
      final style = _viewStyleBeforeLaptop;
      if (style != null) {
        bind.sessionSetViewStyle(sessionId: ffi.sessionId, value: style);
      }
    }
    active.value = false;
    _viewStyleBeforeLaptop = null;
    _ffi = null;
    _onChanged = null;
  }

  void setSetting(LaptopModeSetting value) {
    setting.value = value;
    bind.mainSetLocalOption(
        key: _kSettingOption,
        value: value == LaptopModeSetting.auto ? '' : value.name);
    _update();
  }

  /// Items for the remote page's action menu.
  List<TTextMenu> menus() => [
        for (final value in LaptopModeSetting.values)
          TTextMenu(
            child: Text(translate('Laptop mode: ${value.name}')),
            trailingIcon:
                setting.value == value ? const Icon(Icons.check) : null,
            onPressed: () => setSetting(value),
          ),
      ];

  /// One line for the debug label: hinge status, angle and split.
  String get debugLabel {
    final d = division.value;
    return 'hinge ${hingeAvailable.value ? hingeStatus.value : '-'}'
        ' ${hingeAngle.value.toStringAsFixed(0)}°'
        ' division ${d == null ? '-' : '${d.top.toStringAsFixed(0)}-${d.bottom.toStringAsFixed(0)}'}'
        ' split ${splitTop.value.toStringAsFixed(0)}'
        ' ${setting.value.name}';
  }

  @override
  void didChangeMetrics() {
    // Rotation or a screen change moves the division; ask again once the
    // window has settled.
    _metricsTimer?.cancel();
    _metricsTimer = Timer(const Duration(milliseconds: 100), _refresh);
  }

  Future<void> _refresh() async {
    try {
      _onFoldState(await _channel.invokeMethod('getState'));
    } on MissingPluginException {
      // No bridge on this platform: only the manual setting applies.
      _update();
    } catch (e) {
      debugPrint('Laptop mode: failed to read the hinge: $e');
      _update();
    }
  }

  void _onFoldState(dynamic state) {
    if (state is! Map) return;
    final status = (state['status'] as num?)?.toInt() ?? kHingeUnknown;
    if (status != hingeStatus.value ||
        (state['available'] == true) != hingeAvailable.value) {
      debugPrint('Laptop mode: hinge $state');
    }
    hingeAvailable.value = state['available'] == true;
    hingeStatus.value = status;
    hingeAngle.value = (state['angle'] as num?)?.toDouble() ?? 0;
    Rect? horizontal;
    for (final d in (state['divisions'] as List?) ?? const []) {
      if (d is! Map) continue;
      final rect = Rect.fromLTWH(
          (d['x'] as num).toDouble(),
          (d['y'] as num).toDouble(),
          (d['width'] as num).toDouble(),
          (d['height'] as num).toDouble());
      if (rect.width > rect.height) horizontal = rect;
    }
    division.value = horizontal;
    _update();
  }

  bool _isFolded() {
    if (!hingeAvailable.value || division.value == null) return false;
    final angle = hingeAngle.value;
    if (active.value) {
      return hingeStatus.value != kHingeClosed &&
          angle >= _kKeepMinAngle &&
          angle <= _kKeepMaxAngle;
    }
    return hingeStatus.value == kHingePartiallyOpen &&
        angle >= _kEnterMinAngle &&
        angle <= _kEnterMaxAngle;
  }

  void _update() {
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final height = view.physicalSize.height / view.devicePixelRatio;
    final d = division.value;
    splitTop.value = d?.top ?? height / 2;
    splitBottom.value = d?.bottom ?? height / 2;

    final bool want;
    switch (setting.value) {
      case LaptopModeSetting.on:
        want = true;
      case LaptopModeSetting.off:
        want = false;
      case LaptopModeSetting.auto:
        want = _isFolded();
    }
    _settleTimer?.cancel();
    if (want == active.value) {
      _applyCanvasInset(height, updateView: active.value);
    } else if (setting.value == LaptopModeSetting.auto) {
      _settleTimer = Timer(_kSettleDelay, () => _setActive(want));
    } else {
      _setActive(want);
    }
  }

  void _setActive(bool value) {
    final ffi = _ffi;
    if (ffi == null || active.value == value) return;
    active.value = value;
    if (value) {
      // KeyHelpTools is hidden in laptop mode; drop its canvas adjustment.
      ffi.cursorModel.keyHelpToolsVisibilityChanged(null, false);
    }
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    _applyCanvasInset(view.physicalSize.height / view.devicePixelRatio,
        updateView: false);
    _switchViewStyle(ffi, value);
    _onChanged?.call(value);
  }

  /// Keeps the canvas inside the part of the window above the fold.
  void _applyCanvasInset(double windowHeight, {required bool updateView}) {
    final ffi = _ffi;
    if (ffi == null) return;
    final inset = active.value ? max(0.0, windowHeight - splitTop.value) : 0.0;
    if (ffi.canvasModel.laptopDeckInset == inset) return;
    ffi.canvasModel.laptopDeckInset = inset;
    if (updateView) ffi.canvasModel.updateViewStyle();
  }

  /// Fits the whole remote screen above the fold, and puts the user's view
  /// style back afterwards.
  Future<void> _switchViewStyle(FFI ffi, bool laptop) async {
    final sessionId = ffi.sessionId;
    if (laptop) {
      final style = await bind.sessionGetViewStyle(sessionId: sessionId);
      if (style != null && style != kRemoteViewStyleAdaptive) {
        _viewStyleBeforeLaptop = style;
        await bind.sessionSetViewStyle(
            sessionId: sessionId, value: kRemoteViewStyleAdaptive);
      }
    } else {
      final style = _viewStyleBeforeLaptop;
      _viewStyleBeforeLaptop = null;
      if (style != null) {
        await bind.sessionSetViewStyle(sessionId: sessionId, value: style);
      }
    }
    await ffi.canvasModel.updateViewStyle();
  }
}

/// Shows [screen] alone, or above the fold with the Mac keyboard and trackpad
/// below it while laptop mode is active.
class LaptopModeLayout extends StatelessWidget {
  const LaptopModeLayout({
    super.key,
    required this.screen,
    required this.ffi,
    required this.onShowActions,
    required this.onShowOptions,
  });

  final Widget screen;
  final FFI ffi;
  final VoidCallback onShowActions;
  final VoidCallback onShowOptions;

  @override
  Widget build(BuildContext context) {
    final mode = LaptopMode.instance;
    return Obx(() {
      if (!mode.active.value) return screen;
      // This widget sits inside a SafeArea, so the window's top inset is
      // already above it; the division is in window coordinates.
      final padding = MediaQueryData.fromView(View.of(context)).padding;
      final top = max(0.0, mode.splitTop.value - padding.top);
      final gap = max(0.0, mode.splitBottom.value - mode.splitTop.value);
      // Stretch: the remote page's body has no width of its own and would
      // collapse to zero width, hiding the image.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: top, child: ClipRect(child: screen)),
          SizedBox(height: gap),
          Expanded(
            child: Padding(
              // Keep keys and trackpad clear of the home indicator.
              padding: EdgeInsets.only(bottom: padding.bottom),
              child: LaptopDeck(
                ffi: ffi,
                onShowActions: onShowActions,
                onShowOptions: onShowOptions,
              ),
            ),
          ),
        ],
      );
    });
  }
}
