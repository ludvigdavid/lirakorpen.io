import AuthenticationServices
import Capacitor
import EventKit
import EventKitUI
import Foundation
import UIKit

/// The parts of Lirafotboll that a web page can't do on an iPhone. Called from pages/index.html as Capacitor.Plugins.Lirakorpen.
@objc(LirakorpenPlugin)
public class LirakorpenPlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "LirakorpenPlugin"
    public let jsName = "Lirakorpen"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "appleSignIn", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "share", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "addEvent", returnType: CAPPluginReturnPromise)
    ]
    private var appleCall: CAPPluginCall?
    private var eventCall: CAPPluginCall?
    private let eventStore = EKEventStore()

    // MARK: Sign in with Apple. `nonce` is the SHA-256 of the raw nonce that the page then gives to Supabase.
    @objc func appleSignIn(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            guard self.appleCall == nil else { return call.reject("Already signing in", "BUSY") }
            self.appleCall = call
            let request = ASAuthorizationAppleIDProvider().createRequest()
            request.requestedScopes = [.fullName, .email]
            request.nonce = call.getString("nonce")
            let controller = ASAuthorizationController(authorizationRequests: [request])
            controller.delegate = self
            controller.presentationContextProvider = self
            controller.performRequests()
        }
    }

    // MARK: Share sheet, for a link (`text`, `url`) or a file (`file` as base64, `name`).
    @objc func share(_ call: CAPPluginCall) {
        var items: [Any] = []
        var fileURL: URL?
        if let base64 = call.getString("file") {
            guard let data = Data(base64Encoded: base64) else { return call.reject("Bad file") }
            let name = (call.getString("name") ?? "lirafotboll").replacingOccurrences(of: "/", with: "-")
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            do { try data.write(to: url, options: .atomic) } catch { return call.reject("Could not write the file") }
            fileURL = url
            items.append(url)
        }
        if let text = call.getString("text") { items.append(text) }
        if let link = call.getString("url"), let url = URL(string: link) { items.append(url) }
        guard !items.isEmpty else { return call.reject("Nothing to share") }
        DispatchQueue.main.async {
            let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
            sheet.completionWithItemsHandler = { _, completed, _, _ in
                if let fileURL { try? FileManager.default.removeItem(at: fileURL) }
                call.resolve(["completed": completed])
            }
            sheet.popoverPresentationController?.sourceView = self.bridge?.viewController?.view
            self.bridge?.viewController?.present(sheet, animated: true)
        }
    }

    // MARK: The system's own "new event" sheet. `start` and `end` are milliseconds since 1970.
    @objc func addEvent(_ call: CAPPluginCall) {
        guard let start = call.getDouble("start"), let end = call.getDouble("end") else { return call.reject("Missing time") }
        let show = {
            DispatchQueue.main.async {
                let event = EKEvent(eventStore: self.eventStore)
                event.title = call.getString("title") ?? "Fotboll"
                event.location = call.getString("location")
                event.notes = call.getString("notes")
                event.startDate = Date(timeIntervalSince1970: start / 1000)
                event.endDate = Date(timeIntervalSince1970: end / 1000)
                let editor = EKEventEditViewController()
                editor.eventStore = self.eventStore
                editor.event = event
                editor.editViewDelegate = self
                self.eventCall = call
                self.bridge?.viewController?.present(editor, animated: true)
            }
        }
        if #available(iOS 17.0, *) {
            show() // the sheet runs outside the app and needs no permission
        } else {
            eventStore.requestAccess(to: .event) { granted, _ in granted ? show() : call.reject("No access", "DENIED") }
        }
    }
}

extension LirakorpenPlugin: ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    public func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        bridge?.viewController?.view.window ?? ASPresentationAnchor()
    }

    public func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        defer { appleCall = nil }
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
              let tokenData = credential.identityToken, let token = String(data: tokenData, encoding: .utf8) else {
            appleCall?.reject("No token from Apple")
            return
        }
        appleCall?.resolve([
            "identityToken": token,
            "authorizationCode": credential.authorizationCode.flatMap { String(data: $0, encoding: .utf8) } ?? "",
            "givenName": credential.fullName?.givenName ?? "",
            "familyName": credential.fullName?.familyName ?? ""
        ])
    }

    public func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        defer { appleCall = nil }
        let canceled = (error as? ASAuthorizationError)?.code == .canceled
        appleCall?.reject(error.localizedDescription, canceled ? "CANCELED" : "FAILED")
    }
}

extension LirakorpenPlugin: EKEventEditViewDelegate {
    public func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
        let call = eventCall
        eventCall = nil
        controller.dismiss(animated: true) { call?.resolve(["saved": action == .saved]) }
    }
}
