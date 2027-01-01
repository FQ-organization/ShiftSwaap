import Foundation
import Capacitor
import WidgetKit

/// Receives my week's shifts from the web app (index.html, wkSend) and keeps them where the widget can read them.
@objc(WidgetBridgePlugin)
public class WidgetBridgePlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "WidgetBridgePlugin"
    public let jsName = "WidgetBridge"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "setWeek", returnType: CAPPluginReturnPromise)
    ]

    @objc func setWeek(_ call: CAPPluginCall) {
        guard let json = call.getString("json"), let data = json.data(using: .utf8),
              (try? JSONSerialization.jsonObject(with: data)) != nil else {
            call.reject("json must be a JSON string")
            return
        }
        guard let store = UserDefaults(suiteName: SharedWeek.appGroup) else {
            call.reject("App Group \(SharedWeek.appGroup) is not available")
            return
        }
        store.set(data, forKey: SharedWeek.key)
        WidgetCenter.shared.reloadAllTimelines()
        call.resolve()
    }
}

/// The bridge view controller, with the app's own plugins registered before the page loads.
class MainViewController: CAPBridgeViewController {
    override open func capacitorDidLoad() {
        bridge?.registerPluginInstance(WidgetBridgePlugin())
    }
}
