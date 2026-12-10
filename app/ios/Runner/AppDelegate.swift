import Flutter
import UIKit
import Vision

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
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
