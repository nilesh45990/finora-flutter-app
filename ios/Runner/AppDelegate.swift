import Flutter
import UIKit
import Network

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private let networkEvents = NetworkEvents()

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterEventChannel(name: "com.hisabniti.app/network",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel.setStreamHandler(networkEvents)
  }
}

private class NetworkEvents: NSObject, FlutterStreamHandler {
  private var monitor: NWPathMonitor?
  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    let monitor = NWPathMonitor()
    self.monitor = monitor
    monitor.pathUpdateHandler = { path in
      DispatchQueue.main.async { events(path.status == .satisfied) }
    }
    monitor.start(queue: DispatchQueue(label: "com.hisabniti.network"))
    return nil
  }
  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    monitor?.cancel()
    monitor = nil
    return nil
  }
}
