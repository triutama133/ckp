import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    
    // NOTE: FastText stub commented out - not yet implemented for iOS
    // Uncomment when FastTextStub.swift is added to Xcode project
    // let messenger = self as! FlutterBinaryMessenger
    // _ = FastTextStub(messenger: messenger)
    
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
