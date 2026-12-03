import Flutter
import UIKit

/// Reports the iPhone Duo hinge and its division region to Dart for laptop
/// mode (flutter/lib/mobile/duo/laptop_mode.dart).
///
/// UIKit sends a nil hinge while the view is out of a hinge-aware hierarchy,
/// for example under a full-screen modal, and resumes updates when it returns,
/// so a nil hinge is reported as unavailable rather than ending the updates.
final class DuoFoldBridge: NSObject {
  private let channel: FlutterMethodChannel
  private weak var view: UIView?
  private var hinge: [String: Any] = ["available": false]

  init(viewController: FlutterViewController) {
    channel = FlutterMethodChannel(
      name: "rustdesk/duo_fold", binaryMessenger: viewController.binaryMessenger)
    view = viewController.view
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return result(nil) }
      if call.method == "getState" {
        result(self.state())
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    if #available(iOS 27.1, *) {
      let interaction = UIHingeInteraction { [weak self] _, update in
        self?.hingeChanged(update.hinge)
      }
      viewController.view.addInteraction(interaction)
    }
  }

  @available(iOS 27.1, *)
  private func hingeChanged(_ hinge: UIHinge?) {
    if let hinge = hinge {
      self.hinge = [
        "available": true,
        "status": hinge.status.rawValue,
        "angle": Double(hinge.angle) * 180 / Double.pi,
      ]
    } else {
      self.hinge = ["available": false]
    }
    channel.invokeMethod("onChanged", arguments: state())
  }

  /// Hinge status (0 unknown, 1 closed, 2 partially open, 3 fully open), the
  /// angle in degrees, and every division region in the Flutter view's
  /// coordinates (logical pixels), margins included.
  private func state() -> [String: Any] {
    var state = hinge
    var divisions: [[String: Any]] = []
    if #available(iOS 27.1, *), let view = view {
      for region in view.reservedRegions(kind: .division, options: .includeInactive) {
        divisions.append([
          "x": Double(region.frame.minX),
          "y": Double(region.frame.minY),
          "width": Double(region.frame.width),
          "height": Double(region.frame.height),
          "active": region.isActive,
        ])
      }
    }
    state["divisions"] = divisions
    return state
  }
}
