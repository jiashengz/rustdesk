import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/mobile/duo/laptop_mode.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_test/flutter_test.dart';

class _Input extends Fake implements InputModel {
  @override
  bool shift = false;
  @override
  bool ctrl = false;
  @override
  bool alt = false;
  @override
  bool command = false;
}

class _FFI extends Fake implements FFI {
  @override
  final InputModel inputModel = _Input();
}

void main() {
  testWidgets('the remote screen fills the window above the fold',
      (tester) async {
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    await tester.binding.setSurfaceSize(const Size(669, 951));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final mode = LaptopMode.instance;
    mode.splitTop.value = 455.5;
    mode.splitBottom.value = 495.5;
    mode.active.value = true;
    addTearDown(() => mode.active.value = false);

    const screen = Key('screen');
    await tester.pumpWidget(MaterialApp(
      home: LaptopModeLayout(
        ffi: _FFI(),
        onShowActions: () {},
        onShowOptions: () {},
        // Like the remote page's body, it has no size of its own.
        screen: Container(
          key: screen,
          color: Colors.black,
          child: const Stack(children: [SizedBox.shrink()]),
        ),
      ),
    ));

    expect(tester.getSize(find.byKey(screen)), const Size(669, 455.5));
  });
}
