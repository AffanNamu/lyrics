import BackgroundTasks
import Flutter
import UIKit
import os

/// Keeps a render running after the user leaves the app.
/// iOS 26+: BGContinuedProcessingTask (user-started work that continues in the background; iOS shows its progress).
/// All versions: a UIKit background task (~30 s) as a fallback; after that the app is suspended and FFmpeg simply
/// resumes when the user comes back.
/// Info.plist needs BGTaskSchedulerPermittedIdentifiers containing "<bundle id>.render.*" (added by the iOS workflow).
public class BackgroundRenderPlugin: NSObject, FlutterPlugin {
  private var uiTask: UIBackgroundTaskIdentifier = .invalid
  private var continued: AnyObject?  // BGContinuedProcessingTask on iOS 26+
  private var finishContinued: ((Bool) -> Void)?
  private var title = "Rendering video"
  private var subtitle = ""
  private var fraction = 0.0

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "lyrics_studio/background_render", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(BackgroundRenderPlugin(), channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let a = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "start":
      title = a["title"] as? String ?? "Rendering video"
      subtitle = a["subtitle"] as? String ?? ""
      fraction = 0
      start()
      result(nil)
    case "update":
      fraction = a["fraction"] as? Double ?? fraction
      subtitle = a["subtitle"] as? String ?? subtitle
      report()
      result(nil)
    case "deviceInfo":
      var sys = utsname()
      uname(&sys)
      let model = withUnsafePointer(to: &sys.machine) { $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) } }
      var info: [String: Any] = ["model": "\(model) iOS \(UIDevice.current.systemVersion)"]
      if #available(iOS 13.0, *) { info["availableMb"] = Int(os_proc_available_memory() / 1_048_576) }
      result(info)
    case "stop":
      stop(success: a["success"] as? Bool ?? true)
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func start() {
    stop(success: false)
    uiTask = UIApplication.shared.beginBackgroundTask(withName: "LYRICS render") { [weak self] in
      self?.endUiTask()
    }
    if #available(iOS 26.0, *) { submitContinued() }
  }

  @available(iOS 26.0, *)
  private func submitContinued() {
    guard let bundle = Bundle.main.bundleIdentifier else { return }
    // iOS throws (and closes the app) if the identifier is not allowed in Info.plist, so check first.
    let allowed = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String] ?? []
    guard allowed.contains("\(bundle).render.*") else { return }
    // A new identifier each time: an identifier can only be registered once per launch.
    let id = "\(bundle).render.\(UUID().uuidString)"
    // The handler runs on the main queue, so the expiration handler is in place before it returns.
    let ok = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: DispatchQueue.main) { [weak self] task in
      var finished = false
      let finish: (Bool) -> Void = { success in
        guard !finished else { return }  // completing a task twice is not allowed
        finished = true
        task.setTaskCompleted(success: success)
      }
      task.expirationHandler = { [weak self] in
        // iOS needs the resources back: the app is suspended and the render continues when reopened.
        if let self = self, self.continued === task { self.continued = nil; self.finishContinued = nil }
        finish(false)
      }
      guard let self = self, let continuedTask = task as? BGContinuedProcessingTask else { finish(false); return }
      continuedTask.progress.totalUnitCount = 1000
      self.continued = continuedTask
      self.finishContinued = finish
      self.report()
    }
    guard ok else { return }
    let request = BGContinuedProcessingTaskRequest(identifier: id, title: title, subtitle: subtitle)
    request.strategy = .fail  // start now or not at all (the render is already running)
    do { try BGTaskScheduler.shared.submit(request) } catch { NSLog("LYRICS background render not available: \(error)") }
  }

  private func report() {
    if #available(iOS 26.0, *), let task = continued as? BGContinuedProcessingTask {
      task.progress.completedUnitCount = Int64((min(max(fraction, 0), 1) * 1000).rounded())
      task.updateTitle(title, subtitle: subtitle)
    }
  }

  private func stop(success: Bool) {
    if #available(iOS 26.0, *), let task = continued as? BGContinuedProcessingTask, success {
      task.progress.completedUnitCount = 1000
    }
    finishContinued?(success)
    finishContinued = nil
    continued = nil
    endUiTask()
  }

  private func endUiTask() {
    if uiTask != .invalid {
      UIApplication.shared.endBackgroundTask(uiTask)
      uiTask = .invalid
    }
  }
}
