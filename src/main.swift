// Claude Notify: posts one macOS notification for the Claude Code hook (~/.claude/hooks/notify.sh).
//
//   claude-notify --kind <kind> --title T [--subtitle S] [--body B]
//                 [--sound] [--group G] [--activate <bundle id>] [--tty /dev/ttysNNN]
//
// The kind picks the coloured image shown on the right of the banner (Resources/kind-<kind>.png).
// Clicking a banner relaunches this app with no arguments; it then brings the session back and quits:
// in Apple Terminal, the tab whose tty is `--tty` (selected, its window raised); otherwise, or when that
// tab is gone, `--activate`'s app (the terminal the session runs in).

import AppKit
import UniformTypeIdentifiers
import UserNotifications

func parseArgs() -> [String: String] {
  var result: [String: String] = [:]
  var argv = Array(CommandLine.arguments.dropFirst())
  while let arg = argv.first, arg.hasPrefix("--") {
    argv.removeFirst()
    let key = String(arg.dropFirst(2))
    if key == "sound" {
      result[key] = "1"
    } else if let value = argv.first {
      result[key] = value
      argv.removeFirst()
    }
  }
  return result
}

final class Notifier: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
  let args = parseArgs()

  func applicationDidFinishLaunching(_ notification: Notification) {
    let center = UNUserNotificationCenter.current()
    center.delegate = self
    guard let kind = args["kind"] else {
      // Launched by a click on a banner (or by hand): the response arrives through the delegate.
      DispatchQueue.main.asyncAfter(deadline: .now() + 5) { NSApp.terminate(nil) }
      return
    }
    center.requestAuthorization(options: [.alert, .sound]) { granted, error in
      guard granted else {
        fputs("claude-notify: notifications not allowed (\(error?.localizedDescription ?? "denied"))\n", stderr)
        exit(2)
      }
      self.post(kind: kind, center: center)
    }
  }

  func post(kind: String, center: UNUserNotificationCenter) {
    let content = UNMutableNotificationContent()
    content.title = args["title"] ?? "Claude"
    if let subtitle = args["subtitle"], !subtitle.isEmpty { content.subtitle = subtitle }
    content.body = args["body"] ?? ""
    if args["sound"] != nil { content.sound = .default }
    if let group = args["group"] { content.threadIdentifier = group }
    var info: [String: String] = [:]
    if let activate = args["activate"] { info["activate"] = activate }
    if let tty = args["tty"] { info["tty"] = tty }
    content.userInfo = info
    if let attachment = kindImage(kind) { content.attachments = [attachment] }

    let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
    center.add(request) { error in
      if let error { fputs("claude-notify: \(error.localizedDescription)\n", stderr) }
      exit(error == nil ? 0 : 1)
    }
  }

  /// The kind's image, copied first: the system moves an attachment's file into its own store.
  func kindImage(_ kind: String) -> UNNotificationAttachment? {
    guard let source = Bundle.main.url(forResource: "kind-\(kind)", withExtension: "png") else { return nil }
    let copy = FileManager.default.temporaryDirectory
      .appendingPathComponent("claude-notify-\(UUID().uuidString).png")
    guard (try? FileManager.default.copyItem(at: source, to: copy)) != nil else { return nil }
    return try? UNNotificationAttachment(
      identifier: kind, url: copy,
      options: [UNNotificationAttachmentOptionsTypeHintKey: UTType.png.identifier])
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .list, .sound])
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let info = response.notification.request.content.userInfo
    let activate = info["activate"] as? String
    let tty = info["tty"] as? String
    let focusedTab = activate == "com.apple.Terminal" && tty.map(focusTerminalTab) == true
    if !focusedTab, let id = activate, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
      NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
    completionHandler()
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { NSApp.terminate(nil) }
  }
}

/// Selects the Apple Terminal tab on `tty`, raises its window and brings Terminal forward. False when
/// no tab has that tty (the session was closed) or Terminal may not be scripted (Automation denied).
func focusTerminalTab(_ tty: String) -> Bool {
  guard tty.hasPrefix("/dev/tty"), !tty.contains("\"") else { return false }
  let source = """
    tell application "Terminal"
      repeat with w in windows
        repeat with t in tabs of w
          if tty of t is "\(tty)" then
            set miniaturized of w to false
            set selected of t to true
            set index of w to 1
            activate
            return true
          end if
        end repeat
      end repeat
    end tell
    return false
    """
  var error: NSDictionary?
  let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
  if let error { fputs("claude-notify: \(error)\n", stderr) }
  return result?.booleanValue == true
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let notifier = Notifier()
app.delegate = notifier
app.run()
