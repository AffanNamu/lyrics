import BackgroundTasks
import Flutter
import UIKit

/// Keeps a render running after the user leaves the app.
/// iOS 26+: BGContinuedProcessingTask (user-started work that continues in the background; iOS shows its progress).
/// All versions: a UIKit background task (~30 s) as a fallback; after that the app is suspended and FFmpeg simply
/// resumes when the user comes back.
/// Info.plist needs BGTaskSchedulerPermittedIdentifiers containing "<bundle id>.render.*" (added by the iOS workflow).
public class BackgroundRenderPlugin: NSObject, FlutterPlugin {
  private var uiTask: UIBackgroundTaskIdentifier = .invalid
  private var continued: AnyObject?  // BGContinuedProcessingTask on iOS 26+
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
    // A new identifier each time: an identifier can only be registered once per launch.
    let id = "\(bundle).render.\(UUID().uuidString)"
    let ok = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: nil) { [weak self] task in
      guard let task = task as? BGContinuedProcessingTask else { task.setTaskCompleted(success: false); return }
      DispatchQueue.main.async {
        guard let self = self else { task.setTaskCompleted(success: false); return }
        task.expirationHandler = { [weak self] in
          // iOS needs the resources back: the app will be suspended and the render continues when reopened.
          DispatchQueue.main.async { self?.continued = nil }
          task.setTaskCompleted(success: false)
        }
        task.progress.totalUnitCount = 1000
        self.continued = task
        self.report()
      }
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
    if #available(iOS 26.0, *), let task = continued as? BGContinuedProcessingTask {
      task.progress.completedUnitCount = success ? 1000 : task.progress.completedUnitCount
      task.setTaskCompleted(success: success)
    }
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
