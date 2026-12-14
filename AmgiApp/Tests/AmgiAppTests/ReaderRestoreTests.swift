import AnkiClients
import Dependencies
import Foundation
import Reader
import SwiftUI
import Testing
import UIKit
import WebKit
@testable import ReaderFeature

@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct ReaderRestoreTests {
    @Test func closingBeforeRestoreDoesNotReplaceAnEarlyPageWithZero() {
        var position = EPUBReadingPosition.loading
        #expect(position.savableFraction == nil)
        position.resolve(0.01)
        #expect(position.restoreTarget == 0.01)
        #expect(position.savableFraction == nil)
        position = .reading(0)
        position.resolve(0.8)
        #expect(position.restoreTarget == nil)
        #expect(position.savableFraction == 0)
    }

    @Test func chapterChangeDuringManifestLoadPreservesNewerLocalProgress() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ReaderProgressStore(userDefaults: defaults)
        let older = ReaderSavedProgress(chapterID: 1, progress: 0.8, updatedAt: .distantPast)
        await withDependencies {
            $0.readerProgressSyncClient.loadManifest = {
                store.save(bookID: "book", chapterID: 2, progress: 0.25)
                return ReaderProgressManifest(entries: ["book": older])
            }
        } operation: {
            let result = await ReaderProgressCoordinator(store: store).resolved(bookID: "book")
            #expect(result?.chapterID == 2)
            #expect(result?.progress == 0.25)
            #expect(store.load(bookID: "book") == result)
        }
    }

    @Test(arguments: [false, true])
    func scrollRestoreTracksLayoutUntilReaderTakesOver(vertical: Bool) {
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 320, height: 640))
        let coordinator = ChapterWebView.Coordinator(progress: .constant(0), onTapLookup: nil, onSelectionForNote: nil)
        coordinator.attach(webView: web)
        defer { coordinator.detach() }
        let scroll = web.scrollView
        coordinator.verticalLayout = vertical
        coordinator.didFinishLoad = true
        coordinator.pendingInitialProgress = 0.25
        coordinator.applyPendingInitialProgressIfLoaded()
        scroll.contentSize = CGSize(width: 720, height: 1040)
        #expect((vertical ? scroll.contentOffset.x : scroll.contentOffset.y) == (vertical ? 300 : 100))
        scroll.contentSize = CGSize(width: 1120, height: 1440)
        #expect((vertical ? scroll.contentOffset.x : scroll.contentOffset.y) == (vertical ? 600 : 200))
        coordinator.scrollViewWillBeginDragging(scroll)
        scroll.contentOffset = CGPoint(x: 50, y: 50)
        scroll.contentSize = CGSize(width: 1520, height: 1840)
        coordinator.pendingInitialProgress = 0.8
        coordinator.applyPendingInitialProgressIfLoaded()
        #expect(scroll.contentOffset == CGPoint(x: 50, y: 50))
    }

    @Test(arguments: [false, true])
    func delayedFontsRespectReaderNavigation(turnPage: Bool) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("chapter.html")
        try "<html><body><p>Chapter</p></body></html>".write(to: file, atomically: true, encoding: .utf8)
        let controller = EPUBChapterPageController(
            chapterIndex: 0,
            content: EPUBChapterContent(chapterID: 1, contentURL: file, readAccessURL: directory),
            styleTokens: EPUBReaderStyleTokens(), pendingRestoreFraction: nil
        )
        let probe = ProgressProbe()
        controller.pageDelegate = probe
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true }
        let web = try #require(controller.view as? WKWebView)
        let deadline = ContinuousClock.now.advanced(by: .seconds(8))
        while web.isLoading || web.url == nil {
            try #require(ContinuousClock.now < deadline)
            try await Task.sleep(for: .milliseconds(20))
        }
        _ = try await web.evaluateJavaScript("""
            document.body.innerHTML = 'Start' + '<div style="break-before:column">Page</div>'.repeat(10);
            window.fontGate = new Promise(resolve => window.releaseFonts = resolve);
            Object.defineProperty(document.fonts, 'ready', { get() { window.waiting = true; return window.fontGate; } });
            window.jumps = 0;
            const jump = window.__amgiScrollToFraction;
            window.__amgiScrollToFraction = fraction => { window.jumps++; return jump(fraction); };
            true;
            """)
        controller.restore(toFraction: 0.8)
        while try await web.evaluateJavaScript("!!window.waiting") as? Bool != true {
            try #require(ContinuousClock.now < deadline)
            try await Task.sleep(for: .milliseconds(20))
        }
        _ = try await web.evaluateJavaScript("window.webkit.messageHandlers.progress.postMessage({pageIndex:0,progressFraction:0}); true")
        #expect(probe.fractions.isEmpty)
        if turnPage {
            while web.scrollView.contentSize.width < web.bounds.width * 2 {
                try #require(ContinuousClock.now < deadline)
                try await Task.sleep(for: .milliseconds(20))
            }
            controller.paginate(direction: .forward)
        }
        _ = try await web.callAsyncJavaScript("""
            document.body.insertAdjacentHTML('beforeend', '<div style="break-before:column">Page</div>'.repeat(10));
            window.releaseFonts();
            for (let i = 0; i < 6; i++) await new Promise(requestAnimationFrame);
            """, arguments: [:], in: nil, contentWorld: .page)
        if !turnPage {
            while probe.fractions.isEmpty {
                try #require(ContinuousClock.now < deadline)
                try await Task.sleep(for: .milliseconds(20))
            }
        }
        let jumps = try await web.evaluateJavaScript("window.jumps") as? Int
        #expect(jumps == (turnPage ? 0 : 1))
        if !turnPage {
            let page = try await web.evaluateJavaScript("Math.round(window.scrollX / innerWidth)") as? Int
            #expect(page == 16)
            #expect(probe.fractions == [0.8])
        } else {
            #expect(probe.fractions.first == 0.1)
        }
    }
}

@MainActor
private final class ProgressProbe: EPUBChapterPageControllerDelegate {
    var fractions: [Double] = []
    func epubChapter(_ controller: EPUBChapterPageController, didReportProgressFraction fraction: Double, pageIndex: Int) {
        fractions.append(fraction)
    }
    func epubChapter(_ controller: EPUBChapterPageController, didReportPageInfoIndex pageIndex: Int, pageCount: Int) {}
    func epubChapter(_ controller: EPUBChapterPageController, didTapWord token: String, sentence: String) {}
    func epubChapterDidTapEmptySpace(_ controller: EPUBChapterPageController, atRelativeX relativeX: CGFloat) {}
}
