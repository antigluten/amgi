import AppCore
import Dependencies
import Foundation
import Reader
import Sharing
import SwiftUI
import Testing
import UIKit
import WebKit
@testable import ReaderDictionary
@testable import ReaderFeature
@testable import ReviewFeature

@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct DictionaryPopupPathTests {
    @Test(arguments: [1, 2, 16])
    func cardTapOpensNativeLookupPopup(scanLength: Int) async throws {
        let profileID = "popup-path-" + UUID().uuidString
        let directory = try #require(FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first).appendingPathComponent("ReaderDictionaries").appendingPathComponent(profileID)
        defer { try? FileManager.default.removeItem(at: directory) }
        let runtime = DictionaryLookupRuntime(configStore: .testValue, profileID: profileID)
        let archive = try #require(Bundle(for: DictionaryPopupFixture.self)
            .url(forResource: "scan-length", withExtension: "zip"))
        _ = try await runtime.importArchive(at: archive, kind: .term, requiresSecurityScope: false)
        let suite = "popup-prefs-" + UUID().uuidString
        let preferences = try #require(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        preferences.set(scanLength, forKey: ReaderPreferences.Keys.dictionaryScanLength)
        preferences.set(1, forKey: ReaderPreferences.Keys.dictionaryMaxResults)

        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.rootViewController = UIViewController()
        window.isHidden = false
        defer { window.isHidden = true }
        var matched: String?
        var tappedQuery: String?
        var tapCount = 0
        let card = CardWebView(
            html: "<p><ruby>先生<rt>せんせい</rt></ruby>は来た。</p>",
            autoplayEnabled: false, lookupPopupEnabled: true,
            dictionaryScanLength: preferences.integer(forKey: ReaderPreferences.Keys.dictionaryScanLength),
            onLookupRequested: { query, sentence, _ in
                tapCount += 1
                tappedQuery = query
                guard let query else { return }
                let popup = withDependencies {
                    $0.defaultAppStorage = preferences
                    $0.dictionaryLookupClient.lookup = { query, limit, length in
                        try await runtime.lookup(query, maxResults: limit, scanLength: length)
                    }
                } operation: {
                    LookupPopupView(initialQuery: query, sentence: sentence,
                                    onMatched: { matched = $0 }, onDismiss: {})
                }
                window.rootViewController?.present(UIHostingController(rootView: popup), animated: false)
            }
        )
        let coordinator = card.makeCoordinator()
        let webView = card.makeWebView(coordinator: coordinator)
        window.rootViewController?.view = webView
        defer { CardWebView.dismantleWebView(webView, coordinator: coordinator) }
        card.updateWebView(webView, coordinator: coordinator)
        try #require(try await wait {
            try await webView.evaluateJavaScript("""
                !!document.querySelector('#qa ruby') &&
                Date.now() - amgiCardState().renderedAt >= 300
                """) as? Bool == true
        })
        _ = try await webView.evaluateJavaScript("""
            (() => {
                const node = document.querySelector('#qa ruby').firstChild;
                const range = document.createRange();
                range.setStart(node, 0); range.setEnd(node, 1);
                const rect = range.getBoundingClientRect();
                document.querySelector('#qa ruby').dispatchEvent(new MouseEvent('click', {
                    bubbles: true, clientX: rect.left + rect.width / 2, clientY: rect.top + rect.height / 2
                }));
            })()
            """)
        try #require(try await wait { tapCount > 0 })
        try #require(tappedQuery != nil)
        try #require(try await wait { matched != nil })
        let expected = scanLength == 1 ? "先" : "先生"
        #expect(tappedQuery?.hasPrefix(expected) == true)
        #expect(matched == expected)
        #expect(window.rootViewController?.presentedViewController is UIHostingController<LookupPopupView>)
        window.rootViewController?.dismiss(animated: false)
    }

    @Test func templateTapsDoNotStealOrdinaryTextLookup() async throws {
        var queries: [String] = []
        let card = CardWebView(
            html: "<p id='word'>先生</p><div hidden id='hint'>Hint</div><span id='timer'>0</span>",
            autoplayEnabled: false, lookupPopupEnabled: true,
            onLookupRequested: { query, _, _ in queries.append(query ?? "") }
        )
        let coordinator = card.makeCoordinator()
        let web = card.makeWebView(coordinator: coordinator)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.rootViewController?.view = web
        window.isHidden = false
        defer {
            window.isHidden = true
            CardWebView.dismantleWebView(web, coordinator: coordinator)
        }
        card.updateWebView(web, coordinator: coordinator)
        try #require(try await wait {
            try await web.evaluateJavaScript("!!document.getElementById('word') && Date.now() - amgiCardState().renderedAt >= 300") as? Bool == true
        })
        _ = try await web.callAsyncJavaScript("""
            const word = document.getElementById('word');
            async function tap() {
                const range = document.createRange();
                range.setStart(word.firstChild, 0);
                range.setEnd(word.firstChild, 1);
                const rect = range.getBoundingClientRect();
                word.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true,
                    clientX: rect.left + rect.width / 2, clientY: rect.top + rect.height / 2 }));
                await new Promise(resolve => setTimeout(resolve, 0));
            }
            window.tapWord = tap;
            word.addEventListener('click', () => document.getElementById('hint').hidden = false, { once: true });
            await tap();
            window.addEventListener('click', e => e.preventDefault(), { once: true });
            await tap();
            """, arguments: [:], in: nil, contentWorld: .page)
        #expect(queries.isEmpty)
        _ = try await web.callAsyncJavaScript("""
            document.getElementById('word').addEventListener('click', () => document.getElementById('timer').textContent = '1');
            await window.tapWord();
            """, arguments: [:], in: nil, contentWorld: .page)
        try #require(try await wait { !queries.isEmpty })
        #expect(queries.count == 1)
        #expect(queries.first?.hasPrefix("先") == true)
    }

    @Test func noteReaderSkipsInterleavedRubyReadings() async throws {
        var phrase = ""
        let chapter = ChapterWebView(
            html: "<p style='font-size:48px'><ruby>先<rt>せん</rt>生<rt>せい</rt></ruby>。</p>",
            initialProgress: nil, progress: .constant(0),
            onTapLookup: { phrase = $0 }, onSelectionForNote: nil
        )
        let host = UIHostingController(rootView: chapter)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        func findWebView(_ view: UIView) -> WKWebView? {
            if let web = view as? WKWebView { return web }
            for child in view.subviews {
                if let web = findWebView(child) { return web }
            }
            return nil
        }
        let loaded = try await wait {
            guard let web = findWebView(host.view), !web.isLoading else { return false }
            return try await web.evaluateJavaScript("!!document.querySelector('ruby')") as? Bool == true
        }
        try #require(loaded)
        let web = try #require(findWebView(host.view))
        _ = try await web.evaluateJavaScript("""
            const ruby = document.querySelector('ruby');
            const range = document.createRange();
            range.selectNodeContents(ruby.firstChild);
            const rect = range.getBoundingClientRect();
            ruby.dispatchEvent(new MouseEvent('click', {
                bubbles: true, clientX: rect.left + rect.width * 0.75, clientY: rect.top + rect.height / 2
            }));
            """)
        let received = try await wait { !phrase.isEmpty }
        try #require(received)
        #expect(phrase == "先生")
    }

    private func wait(_ condition: () async throws -> Bool) async throws -> Bool {
        for _ in 0..<100 {
            if try await condition() { return true }
            try await Task.sleep(for: .milliseconds(100))
        }
        return false
    }
}

extension DictionaryPopupPathTests {
    @Test(arguments: [1, 2, 16], [false, true])
    func verticalEPUBLookupAndDictionaryOrder(scanLength: Int, reversed: Bool) async throws {
        let profileID = "epub-path-" + UUID().uuidString
        let directory = try #require(FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first).appendingPathComponent("ReaderDictionaries").appendingPathComponent(profileID)
        defer { try? FileManager.default.removeItem(at: directory) }
        let runtime = DictionaryLookupRuntime(configStore: .testValue, profileID: profileID)
        for name in ["scan-length", "scan-order"] {
            let archive = try #require(Bundle(for: DictionaryPopupFixture.self)
                .url(forResource: name, withExtension: "zip"))
            _ = try await runtime.importArchive(at: archive, kind: .term, requiresSecurityScope: false)
        }
        let state = try await runtime.loadState()
        #expect(state.termDictionaries.count == 2)
        let ordered = reversed ? Array(state.termDictionaries.reversed()) : state.termDictionaries
        _ = try await runtime.reorder(kind: .term, dictionaryIDs: ordered.map(\.id))
        let suite = "epub-prefs-" + UUID().uuidString
        let preferences = try #require(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        preferences.set(scanLength, forKey: ReaderPreferences.Keys.dictionaryScanLength)
        preferences.set(2, forKey: ReaderPreferences.Keys.dictionaryMaxResults)
        let pageDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(profileID)
        try FileManager.default.createDirectory(at: pageDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pageDirectory) }
        let chapter = pageDirectory.appendingPathComponent("chapter.xhtml")
        try "<html xmlns=\"http://www.w3.org/1999/xhtml\"><head><title>Lookup</title></head><body><p>先生は来た。</p></body></html>"
            .write(to: chapter, atomically: true, encoding: .utf8)
        let controller = EPUBChapterPageController(
            chapterIndex: 0,
            content: EPUBChapterContent(chapterID: 1, contentURL: chapter, readAccessURL: pageDirectory),
            styleTokens: EPUBReaderStyleTokens(verticalMode: true, scanLength: scanLength),
            pendingRestoreFraction: nil
        )
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true }
        var matched: String?
        var tappedQuery: String?
        var tapCount = 0
        let delegate = EPUBLookupProbe { query, sentence in
            tapCount += 1
            tappedQuery = query
            let popup = withDependencies {
                $0.defaultAppStorage = preferences
                $0.dictionaryLookupClient.lookup = { query, limit, length in
                    try await runtime.lookup(query, maxResults: limit, scanLength: length)
                }
            } operation: {
                LookupPopupView(initialQuery: query, sentence: sentence,
                                onMatched: { matched = $0 }, onDismiss: {})
            }
            controller.present(UIHostingController(rootView: popup), animated: false)
        }
        controller.pageDelegate = delegate
        let webView = try #require(controller.view as? WKWebView)
        try #require(try await wait {
            try await webView.evaluateJavaScript("""
                document.querySelector('.amgi-tok')?.textContent === '先' &&
                getComputedStyle(document.body).writingMode === 'vertical-rl' &&
                window.__amgiLookupScanLength === \(scanLength)
                """) as? Bool == true
        })
        let tappedVisibleText = try await webView.evaluateJavaScript("""
            (() => {
                const token = document.querySelector('.amgi-tok');
                const rect = token.getBoundingClientRect();
                const left = Math.max(0, rect.left), right = Math.min(innerWidth, rect.right);
                const top = Math.max(0, rect.top), bottom = Math.min(innerHeight, rect.bottom);
                if (left >= right || top >= bottom) return false;
                token.dispatchEvent(new MouseEvent('click', { bubbles: true,
                    clientX: (left + right) / 2, clientY: (top + bottom) / 2 }));
                return true;
            })()
            """) as? Bool
        try #require(tappedVisibleText == true)
        try #require(try await wait { tapCount > 0 })
        try #require(tappedQuery != nil)
        try #require(try await wait { matched != nil })
        let expected = scanLength == 1 ? "先" : "先生"
        #expect(tappedQuery?.hasPrefix(expected) == true)
        #expect(matched == expected)
        #expect(controller.presentedViewController is UIHostingController<LookupPopupView>)
        controller.dismiss(animated: false)

        // Each dictionary holds a distinct same-length match, so only dictionary order picks the first entry.
        let result = try await runtime.lookup(try #require(tappedQuery), maxResults: 2, scanLength: scanLength)
        #expect(result.entries.count == 2)
        #expect(Set(result.entries.compactMap { $0.structuredGlossaries.first?.dictionary }).count == 2)
        #expect(result.entries.first?.structuredGlossaries.first?.dictionary == ordered.first?.title)
    }
}

private final class DictionaryPopupFixture: NSObject {}

@MainActor
private final class EPUBLookupProbe: EPUBChapterPageControllerDelegate {
    let tapped: (String, String) -> Void
    init(tapped: @escaping (String, String) -> Void) { self.tapped = tapped }
    func epubChapter(_ controller: EPUBChapterPageController, didReportPageInfoIndex pageIndex: Int, pageCount: Int) {}
    func epubChapter(_ controller: EPUBChapterPageController, didReportProgressFraction fraction: Double, pageIndex: Int) {}
    func epubChapterDidTapEmptySpace(_ controller: EPUBChapterPageController, atRelativeX relativeX: CGFloat) {}
    func epubChapter(_ controller: EPUBChapterPageController, didTapWord token: String, sentence: String) {
        tapped(token, sentence)
    }
}
