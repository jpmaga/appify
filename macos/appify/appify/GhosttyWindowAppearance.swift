import AppKit
import GhosttyKit
import ObjectiveC.runtime

/// Window settings copied out of the finalised Ghostty config. Appify frees the config
/// once the Ghostty app exists, so the window reads these Swift-owned values instead.
struct GhosttyWindowAppearance {
  /// False only for `window-decoration = none`; every other value keeps the standard frame.
  let decorated: Bool
  let backgroundOpacity: Double
  let backgroundColor: NSColor

  init(config: ghostty_config_t) {
    decorated = Self.string(config, key: "window-decoration") != "none"

    var opacity: Double = 1
    _ = Self.get(config, key: "background-opacity", into: &opacity)
    backgroundOpacity = opacity

    var color = ghostty_config_color_s()
    if Self.get(config, key: "background", into: &color) {
      backgroundColor = NSColor(
        srgbRed: CGFloat(color.r) / 255,
        green: CGFloat(color.g) / 255,
        blue: CGFloat(color.b) / 255,
        alpha: 1
      )
    } else {
      backgroundColor = .windowBackgroundColor
    }
  }

  /// Removes the title bar and frame for `window-decoration = none`. The window keeps
  /// `.resizable`, so its edges still resize it.
  func applyDecoration(to window: NSWindow) {
    guard !decorated else { return }
    Self.allowKeyAndMainStatus(for: window)
    window.styleMask.remove(.titled)
  }

  /// Mirrors the pinned Ghostty `TerminalWindow.syncAppearance`: a translucent background
  /// needs a non-opaque window with an almost clear background, so the alpha Ghostty
  /// renders into its own background shows through. The window's overall alpha stays at
  /// 1, so text keeps full opacity. Native fullscreen is always opaque, as in Ghostty.
  func applyBackground(to window: NSWindow, forceOpaque: Bool) {
    let translucent =
      backgroundOpacity < 1 && !forceOpaque && !window.styleMask.contains(.fullScreen)
    if translucent {
      window.isOpaque = false
      // Ghostty uses this rather than .clear to match Terminal.app's compositing.
      window.backgroundColor = .white.withAlphaComponent(0.001)
    } else {
      window.isOpaque = true
      window.backgroundColor = backgroundColor
    }
  }

  /// AppKit refuses key and main status to a window without a title bar, which leaves
  /// the terminal without focus events or `.activeInKeyWindow` mouse tracking. Ghostty's
  /// own window class overrides `canBecomeKey` and `canBecomeMain` to return true.
  /// SwiftUI chooses this window's class, and key-value observing has already swapped in
  /// its own subclass that must stay in place, so the override is added to SwiftUI's
  /// window class instead. Titled windows keep AppKit's original answer.
  private static func allowKeyAndMainStatus(for window: NSWindow) {
    var windowClass: AnyClass = object_getClass(window)!
    while NSStringFromClass(windowClass).hasPrefix("NSKVONotifying_"),
      let superclass = class_getSuperclass(windowClass)
    {
      windowClass = superclass
    }
    allowStatusWithoutTitleBar(windowClass, #selector(getter: NSWindow.canBecomeKey))
    allowStatusWithoutTitleBar(windowClass, #selector(getter: NSWindow.canBecomeMain))
  }

  private static func allowStatusWithoutTitleBar(_ windowClass: AnyClass, _ selector: Selector) {
    typealias Getter = @convention(c) (NSWindow, Selector) -> Bool
    let original = unsafeBitCast(
      class_getMethodImplementation(windowClass, selector), to: Getter.self)
    let override: @convention(block) (NSWindow) -> Bool = { window in
      window.styleMask.contains(.titled) ? original(window, selector) : true
    }
    // "B@:" is the Objective-C type encoding of a BOOL getter.
    class_replaceMethod(windowClass, selector, imp_implementationWithBlock(override), "B@:")
  }

  private static func string(_ config: ghostty_config_t, key: String) -> String? {
    var value: UnsafePointer<CChar>?
    guard get(config, key: key, into: &value), let value else { return nil }
    return String(cString: value)
  }

  private static func get<T>(_ config: ghostty_config_t, key: String, into value: inout T) -> Bool {
    key.withCString { keyPtr in
      ghostty_config_get(config, &value, keyPtr, UInt(strlen(keyPtr)))
    }
  }
}
