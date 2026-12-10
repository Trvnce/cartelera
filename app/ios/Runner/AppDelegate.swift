import EventKit
import EventKitUI
import Flutter
import UIKit
import Vision

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, EKEventEditViewDelegate {
  private let calendarStore = EKEventStore()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    // Texto y códigos de una entrada en imagen (lib/data/ticket_ocr.dart): se leen con
    // Vision, en el propio iPhone, sin enviar la imagen a ningún sitio.
    let ocr = FlutterMethodChannel(
      name: "cartelera/ticket_ocr",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    // Añadir el pase de una entrada al calendario (lib/data/ticket_calendar.dart): la hoja
    // de «nuevo evento» de Apple, ya rellena; la persona lo guarda o lo cancela.
    let calendar = FlutterMethodChannel(
      name: "cartelera/calendar",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    calendar.setMethodCallHandler { [weak self] call, result in
      guard call.method == "add", let self = self,
        let args = call.arguments as? [String: Any]
      else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.addToCalendar(args, result: result)
    }

    ocr.setMethodCallHandler { call, result in
      guard call.method == "scan",
        let args = call.arguments as? [String: Any],
        let path = args["path"] as? String
      else {
        result(FlutterMethodNotImplemented)
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        let read = AppDelegate.scan(path: path)
        DispatchQueue.main.async {
          result(read ?? FlutterError(code: "scan", message: "Vision no ha podido leer la imagen", details: nil))
        }
      }
    }
  }

  private func addToCalendar(_ args: [String: Any], result: @escaping FlutterResult) {
    let present = {
      let event = EKEvent(eventStore: self.calendarStore)
      event.title = args["title"] as? String
      event.location = args["location"] as? String
      event.notes = args["notes"] as? String
      if let start = (args["start"] as? NSNumber)?.doubleValue {
        event.startDate = Date(timeIntervalSince1970: start / 1000)
      }
      if let end = (args["end"] as? NSNumber)?.doubleValue {
        event.endDate = Date(timeIntervalSince1970: end / 1000)
      }
      let editor = EKEventEditViewController()
      editor.eventStore = self.calendarStore
      editor.event = event
      editor.editViewDelegate = self
      guard let top = AppDelegate.topController() else {
        result(false)
        return
      }
      top.present(editor, animated: true)
      result(true)
    }
    // Desde iOS 17 la hoja de Apple no necesita permiso; antes hay que pedirlo.
    if #available(iOS 17.0, *) {
      present()
    } else {
      calendarStore.requestAccess(to: .event) { granted, _ in
        DispatchQueue.main.async {
          if granted { present() } else { result(false) }
        }
      }
    }
  }

  func eventEditViewController(
    _ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction
  ) {
    controller.dismiss(animated: true)
  }

  private static func topController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let window = scenes.flatMap { $0.windows }.first { $0.isKeyWindow } ?? scenes.first?.windows.first
    var top = window?.rootViewController
    while let next = top?.presentedViewController { top = next }
    return top
  }

  /// `{lines: [{t, x, y, w, h}], codes: [{v, f}]}`; `nil` si la imagen no se puede leer.
  /// Las medidas van en milésimas de la imagen, con el origen arriba a la izquierda.
  private static func scan(path: String) -> [String: Any]? {
    let text = VNRecognizeTextRequest()
    text.recognitionLevel = .accurate
    text.recognitionLanguages = ["es-ES", "en-US"]
    text.usesLanguageCorrection = false
    let codes = VNDetectBarcodesRequest()
    // Con la URL, Vision respeta el giro que marque la foto (EXIF).
    let handler = VNImageRequestHandler(url: URL(fileURLWithPath: path), options: [:])
    do {
      try handler.perform([text, codes])
    } catch {
      return nil
    }
    var lines: [[String: Any]] = []
    for o in text.results ?? [] {
      guard let s = o.topCandidates(1).first?.string else { continue }
      let b = o.boundingBox
      lines.append([
        "t": s,
        "x": Double(b.minX) * 1000,
        "y": Double(1 - b.maxY) * 1000,
        "w": Double(b.width) * 1000,
        "h": Double(b.height) * 1000,
      ])
    }
    var found: [[String: Any]] = []
    // De arriba abajo, como en el papel: «entrada 1», «entrada 2»… (en Vision, la «y»
    // crece hacia arriba).
    let sorted = (codes.results ?? []).sorted {
      $0.boundingBox.maxY != $1.boundingBox.maxY
        ? $0.boundingBox.maxY > $1.boundingBox.maxY
        : $0.boundingBox.minX < $1.boundingBox.minX
    }
    for o in sorted {
      guard let v = o.payloadStringValue, !v.isEmpty else { continue }
      found.append(["v": v, "f": AppDelegate.format(o.symbology)])
    }
    return ["lines": lines, "codes": found]
  }

  /// Nombre del tipo de código, el mismo que usa la parte de Dart para pintarlo.
  private static func format(_ s: VNBarcodeSymbology) -> String {
    switch s {
    case .qr: return "qr"
    case .aztec: return "aztec"
    case .pdf417: return "pdf417"
    case .dataMatrix: return "datamatrix"
    case .code128: return "code128"
    case .code39, .code39Checksum, .code39FullASCII, .code39FullASCIIChecksum: return "code39"
    case .code93, .code93i: return "code93"
    case .ean13: return "ean13"
    case .ean8: return "ean8"
    case .itf14, .i2of5, .i2of5Checksum: return "itf"
    case .upce: return "upce"
    default: return "otro"
    }
  }
}
