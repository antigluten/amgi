//
//  CardWebViewCoordinator.swift
//  ReviewFeature
//
//  Created by Vladimir Gusev on 01.05.2026.
//

import OSLog
import AppCore
import Foundation
import WebKit
import SwiftUI
import AVFoundation
import UIKit
import SafariServices
import AmgiCardWeb

private final class TTSUtterance: AVSpeechUtterance {
    var token = 0
}

// MARK: - CardWebViewCoordinator

/// WKNavigationDelegate + WKScriptMessageHandler + AVSpeechSynthesizerDelegate
/// for CardWebView.  Lifted from the DreamAfar fork (AnkiApp/Sources/Review/CardWebView.swift
/// — nested `Coordinator` class, lines ~1757-2053) and promoted to a top-level type.
///
/// The coordinator is responsible for:
///  - Receiving the 7 JS bridge messages (amgi* names)
///  - Calling back to the SwiftUI layer via stored closures
///  - AVSpeechSynthesizer integration for TTS
///  - Frame-load lifecycle so per-card evaluateJavaScript runs at the right moment
@MainActor
final class CardWebViewCoordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler, AVSpeechSynthesizerDelegate {

    // MARK: State tracked across updates

    var lastPageSignature: String?
    var lastContentSignature: String?
    var lastReplayRequestID: Int = 0
    var lastStopAudioRequestID: Int = 0
    var lastLookupHighlightGeneration: Int = 0
    var isPageLoaded = false
    var pendingUpdateScript: String?
    var bodyPaddingBottom = 16
    var paddingScript: String { "amgiSetBodyPaddingBottom(\(bodyPaddingBottom));" }
    var openLinksExternally: Bool = true
    weak var currentWebView: WKWebView?

    // MARK: Callbacks (injected by makeCoordinator)

    private let onAudioStateChange: ((Bool) -> Void)?
    private let onCardBackgroundColorChange: ((Color, Bool) -> Void)?
    private let onLookupRequested: ((String?, String?, CGPoint) -> Void)?
    private let onShowAnswerRequested: (() -> Void)?

    // MARK: Private state

    private var lastThemePayload: String?
    private let speechSynthesizer = AVSpeechSynthesizer()
    private var activeUtterance: TTSUtterance?
    private var ttsRequestID: String?
    private var lastTTSToken = 0

    // MARK: Init

    init(
        onAudioStateChange: ((Bool) -> Void)? = nil,
        onCardBackgroundColorChange: ((Color, Bool) -> Void)? = nil,
        onLookupRequested: ((String?, String?, CGPoint) -> Void)? = nil,
        onShowAnswerRequested: (() -> Void)? = nil
    ) {
        self.onAudioStateChange = onAudioStateChange
        self.onCardBackgroundColorChange = onCardBackgroundColorChange
        self.onLookupRequested = onLookupRequested
        self.onShowAnswerRequested = onShowAnswerRequested
        super.init()
        speechSynthesizer.delegate = self
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == "amgiShowAnswer" {
            onShowAnswerRequested?()
            return
        }

        if message.name == "amgiAudioState" {
            if let isPlaying = message.body as? Bool {
                onAudioStateChange?(isPlaying)
            } else if let number = message.body as? NSNumber {
                onAudioStateChange?(number.boolValue)
            }
            return
        }

        if message.name == "amgiStopTts" {
            stopTTS()
            return
        }

        if message.name == "amgiSpeakTts" {
            speakTTS(from: message.body)
            return
        }


        if message.name == "amgiCardTheme" {
            guard let body = message.body as? [String: Any] else { return }
            let colorString = body["backgroundColor"] as? String ?? ""
            let isDark = (body["isDark"] as? Bool) ?? false
            let payload = colorString + "|" + String(isDark)
            guard payload != lastThemePayload else { return }
            lastThemePayload = payload
            guard let color = Self.parseCSSColor(colorString) else { return }
            onCardBackgroundColorChange?(color, isDark)
            return
        }

        if message.name == "amgiLookupText" {
            // Silently drop when no lookup callback is wired (inert behavior per Q1 resolution).
            guard let body = message.body as? [String: Any] else { return }
            let text = body["text"] as? String
            let sentence = body["sentence"] as? String
            let x = (body["x"] as? NSNumber).map { CGFloat(truncating: $0) } ?? 0
            let y = (body["y"] as? NSNumber).map { CGFloat(truncating: $0) } ?? 0
            onLookupRequested?(text, sentence, CGPoint(x: x, y: y))
            return
        }

        guard message.name == "amgiOpenLink" else { return }
        let href: String?
        if let string = message.body as? String {
            href = string
        } else {
            href = nil
        }

        guard let href, !href.isEmpty else { return }
        openLink(href)
    }

    // MARK: - AVSpeechSynthesizerDelegate

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        guard let token = (utterance as? TTSUtterance)?.token else { return }
        Task { @MainActor [weak self] in
            guard let self, self.activeUtterance?.token == token else { return }
            self.onAudioStateChange?(true)
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        guard let token = (utterance as? TTSUtterance)?.token else { return }
        Task { @MainActor [weak self] in
            self?.finishTTS(token)
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        guard let token = (utterance as? TTSUtterance)?.token else { return }
        Task { @MainActor [weak self] in
            self?.finishTTS(token)
        }
    }

    // MARK: - TTS

    func stopTTS() {
        let hadUtterance = activeUtterance != nil
        activeUtterance = nil
        ttsRequestID = nil
        speechSynthesizer.stopSpeaking(at: .immediate)
        if hadUtterance { onAudioStateChange?(false) }
    }

    private func finishTTS(_ token: Int) {
        guard activeUtterance?.token == token else { return }
        activeUtterance = nil
        let requestID = ttsRequestID
        ttsRequestID = nil
        // A JS-driven request ends the state itself: it sends true for the next queue item or false after the last.
        guard requestID != nil else {
            onAudioStateChange?(false)
            return
        }
        echoTTSFinished(requestID)
    }

    private func echoTTSFinished(_ requestID: String?) {
        guard let requestID else { return }
        // The page may have been replaced; if nothing handled the id and nothing else is playing, JS will never end the audio state.
        guard let webView = currentWebView,
              let data = try? JSONSerialization.data(withJSONObject: [requestID]),
              let argument = String(data: data, encoding: .utf8) else {
            onAudioStateChange?(false)
            return
        }
        webView.evaluateJavaScript("(window.amgiTtsFinished?.(\(argument)[0]) === true) || window.__amgiAudioPlaying === true") { [weak self] result, _ in
            if result as? Bool != true { self?.onAudioStateChange?(false) }
        }
    }

    // MARK: - WKNavigationDelegate

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }

        // Cards render untrusted, shared-deck-authored HTML and JS, so the
        // only navigations allowed are the app's own asset scheme and the
        // about: document itself. `file:` and `javascript:` were whitelisted
        // here, which removed the app's own guard against a card navigating
        // the frame to a local file or injecting script through a URL.
        let scheme = url.scheme?.lowercased()
        if scheme == "about" || scheme == CardAssetPath.scheme {
            decisionHandler(.allow)
            return
        }
        if url.isFileURL || scheme == "javascript" {
            Log.review.error("Blocked \(scheme ?? "unknown", privacy: .public) navigation from card content")
            decisionHandler(.cancel)
            return
        }

        let isWebLink = scheme == "http" || scheme == "https"
        guard isWebLink else {
            Log.review.error("Blocked script-initiated \(scheme ?? "unknown", privacy: .public) navigation from card content")
            decisionHandler(.cancel)
            return
        }
        if openLinksExternally {
            decisionHandler(.cancel)
            DispatchQueue.main.async { self.openExternally(url) }
        } else {
            // Keep http/https inside WKWebView when external opening is disabled.
            decisionHandler(.allow)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isPageLoaded = true

        guard let pendingUpdateScript else { return }
        self.pendingUpdateScript = nil
        webView.evaluateJavaScript(paddingScript + pendingUpdateScript) { _, error in
            if let error {
                Log.review.error("evaluateJavaScript error: \(error)")
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        Log.review.error("Navigation failed: \(error)")
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        Log.review.error("Provisional navigation failed: \(error)")
    }

}

extension CardWebViewCoordinator {
    static let linkWorld = WKContentWorld.world(name: "amgiLinks")

    static let linkTapScript = """
        document.addEventListener('click', function(event) {
            if (!event.isTrusted) return;
            var anchor = event.target && event.target.closest ? event.target.closest('a[href]') : null;
            if (!anchor) return;
            var href = anchor.getAttribute('href');
            if (!href || href.startsWith('#') || href.startsWith('javascript:')) return;
            event.preventDefault();
            window.webkit.messageHandlers.amgiOpenLink.postMessage(anchor.href || href);
        }, true);
        """
}

private extension CardWebViewCoordinator {
    func speakTTS(from body: Any) {
        guard let payload = body as? [String: Any] else { return }
        let requestID = payload["requestID"] as? String
        let text = (payload["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty else {
            echoTTSFinished(requestID)
            return
        }

        stopTTS()

        let utterance = TTSUtterance(string: text)
        lastTTSToken += 1
        utterance.token = lastTTSToken
        let lang = ((payload["lang"] as? String) ?? "").replacingOccurrences(of: "_", with: "-")
        let preferredVoices = ((payload["voices"] as? String) ?? "")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if let voice = preferredVoice(lang: lang, preferredNames: preferredVoices) {
            utterance.voice = voice
        } else if !lang.isEmpty {
            utterance.voice = AVSpeechSynthesisVoice(language: lang)
        }

        let speedMultiplier = Float((payload["speed"] as? String) ?? "") ?? 1
        let mappedRate = AVSpeechUtteranceDefaultSpeechRate * max(0.25, min(speedMultiplier, 2.0))
        utterance.rate = min(max(mappedRate, AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
        activeUtterance = utterance
        ttsRequestID = requestID
        speechSynthesizer.speak(utterance)
    }

    func preferredVoice(lang: String, preferredNames: [String]) -> AVSpeechSynthesisVoice? {
        let voices = AVSpeechSynthesisVoice.speechVoices()

        for preferredName in preferredNames {
            if let voice = voices.first(where: { $0.identifier.caseInsensitiveCompare(preferredName) == .orderedSame }) {
                return voice
            }
            if let voice = voices.first(where: { $0.name.caseInsensitiveCompare(preferredName) == .orderedSame }) {
                return voice
            }
        }

        guard !lang.isEmpty else { return nil }
        return voices.first(where: { $0.language.caseInsensitiveCompare(lang) == .orderedSame })
            ?? voices.first(where: { $0.language.lowercased().hasPrefix(lang.lowercased()) })
    }

    // MARK: - Link handling

    func openLink(_ href: String) {
        let resolvedURL = URL(string: href, relativeTo: currentWebView?.url)?.absoluteURL
            ?? URL(string: href)

        guard let url = resolvedURL else { return }

        let scheme = url.scheme?.lowercased()
        let isWebLink = scheme == "http" || scheme == "https"

        if isWebLink, !openLinksExternally {
            currentWebView?.load(URLRequest(url: url))
            return
        }

        DispatchQueue.main.async { self.openExternally(url) }
    }

    func openExternally(_ url: URL) {
        if url.scheme == "http" || url.scheme == "https" {
            presentSafariView(url: url)
        } else {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
    }

    func presentSafariView(url: URL) {
        // `.first` could pick a background scene and `windows.first` is not
        // necessarily the key window, so under multi-window or Stage Manager
        // a tapped card link could present on the wrong window — or nowhere.
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }),
              let root = scene.keyWindow?.rootViewController else {
            UIApplication.shared.open(url)
            return
        }
        var topVC = root
        while let presented = topVC.presentedViewController {
            topVC = presented
        }
        let safari = SFSafariViewController(url: url)
        topVC.present(safari, animated: true)
    }

    // MARK: - CSS color parsing

    static func parseCSSColor(_ cssColor: String) -> Color? {
        let trimmed = cssColor.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.hasPrefix("#") {
            return parseHexColor(trimmed)
        }

        if trimmed.hasPrefix("rgb(") || trimmed.hasPrefix("rgba(") {
            let pattern = #"rgba?\((\d+)\s*,\s*(\d+)\s*,\s*(\d+)(?:\s*,\s*([\d.]+))?\)"#
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
            let range = NSRange(location: 0, length: trimmed.utf16.count)
            guard let match = regex.firstMatch(in: trimmed, options: [], range: range) else { return nil }

            func component(_ idx: Int) -> Double {
                guard let r = Range(match.range(at: idx), in: trimmed) else { return 0 }
                let value = Double(trimmed[r]) ?? 0
                return max(0, min(255, value)) / 255.0
            }

            var alpha: Double = 1
            if match.range(at: 4).location != NSNotFound,
               let r = Range(match.range(at: 4), in: trimmed) {
                let value = Double(trimmed[r]) ?? 1
                alpha = max(0, min(1, value))
            }

            return Color(red: component(1), green: component(2), blue: component(3), opacity: alpha)
        }

        if trimmed == "transparent" {
            return .clear
        }

        return nil
    }

    static func parseHexColor(_ hex: String) -> Color? {
        let value = String(hex.dropFirst())
        let chars = Array(value)
        func hexByte(_ a: Character, _ b: Character) -> UInt8 {
            UInt8(String([a, b]), radix: 16) ?? 0
        }

        switch chars.count {
        case 3:
            let r = hexByte(chars[0], chars[0])
            let g = hexByte(chars[1], chars[1])
            let b = hexByte(chars[2], chars[2])
            return Color(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255)
        case 6:
            let r = hexByte(chars[0], chars[1])
            let g = hexByte(chars[2], chars[3])
            let b = hexByte(chars[4], chars[5])
            return Color(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255)
        case 8:
            let r = hexByte(chars[0], chars[1])
            let g = hexByte(chars[2], chars[3])
            let b = hexByte(chars[4], chars[5])
            let a = hexByte(chars[6], chars[7])
            return Color(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255, opacity: Double(a) / 255)
        default:
            return nil
        }
    }
}
