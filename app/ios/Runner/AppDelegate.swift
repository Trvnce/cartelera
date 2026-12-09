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

    // Texto de una entrada en imagen (lib/data/ticket_ocr.dart): se lee con Vision, en el
    // propio iPhone, sin enviar la imagen a ningún sitio.
    let ocr = FlutterMethodChannel(
      name: "cartelera/ticket_ocr",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    ocr.setMethodCallHandler { call, result in
      guard call.method == "text",
        let args = call.arguments as? [String: Any],
        let path = args["path"] as? String
      else {
        result(FlutterMethodNotImplemented)
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        let text = AppDelegate.recognizeText(path: path)
        DispatchQueue.main.async { result(text) }
      }
    }
  }

  /// Texto de la imagen, línea a línea; `nil` si no se puede leer.
  private static func recognizeText(path: String) -> String? {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.recognitionLanguages = ["es-ES", "en-US"]
    request.usesLanguageCorrection = false
    // Con la URL, Vision respeta el giro que marque la foto (EXIF).
    let handler = VNImageRequestHandler(url: URL(fileURLWithPath: path), options: [:])
    do {
      try handler.perform([request])
    } catch {
      return nil
    }
    let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    return lines.joined(separator: "\n")
  }
}
