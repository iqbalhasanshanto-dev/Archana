import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    ArcanaSecurityPlugin.register(
      with: flutterViewController.registrar(forPlugin: "ArcanaSecurityPlugin"),
      window: self
    )
    ArcanaAutofillPlugin.register(
      with: flutterViewController.registrar(forPlugin: "ArcanaAutofillPlugin")
    )

    super.awakeFromNib()
  }
}
