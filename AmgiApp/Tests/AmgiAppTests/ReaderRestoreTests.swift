import AnkiClients
import AnkiKit
import Dependencies
import Foundation
import Reader
import SwiftUI
import Testing
import UIKit
import WebKit
@testable import AppShared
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
        let probe = try ProgressCollections()
        defer { probe.cleanUp() }
        let first = probe.coordinator()
        let store = try #require(first.store)
        let older = ReaderSavedProgress(chapterID: 1, progress: 0.8, updatedAt: .distantPast)
        probe.manifests["a"] = ReaderProgressManifest(entries: ["book": older])
        probe.onLoad = { store.save(bookID: "book", chapterID: 2, progress: 0.25) }
        let result = await first.resolved(bookID: "book")
        #expect(result?.chapterID == 2)
        #expect(result?.progress == 0.25)
        #expect(store.load(bookID: "book") == result)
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
@Suite(.timeLimit(.minutes(1)))
struct ReaderProfileBoundaryTests {
    @Test func anotherProfileCannotRestoreCachedProgress() async throws {
        let probe = try ProgressCollections()
        defer { probe.cleanUp() }
        let saved = ReaderSavedProgress(chapterID: 7, progress: 0.75, updatedAt: .distantPast)
        probe.manifests["a"] = ReaderProgressManifest(entries: ["book": saved])
        let first = probe.coordinator()
        #expect(await first.resolved(bookID: "book") == saved)
        #expect(first.store?.load(bookID: "book") == saved)

        probe.select("b")
        let second = probe.coordinator()
        #expect(await second.resolved(bookID: "book") == nil)
    }

    @Test func anotherProfileCannotDrainPendingPushes() async throws {
        let probe = try ProgressCollections()
        defer { probe.cleanUp() }
        let first = probe.coordinator()
        let store = try #require(first.store)
        store.save(bookID: "book", chapterID: 7, progress: 0.75)
        store.markPendingPush(bookID: "book")

        probe.select("b")
        await probe.coordinator().flushPendingPushes()
        #expect(probe.manifests["b"] == nil)
        #expect(store.pendingPushBookIDs() == ["book"])

        probe.select("a")
        await probe.coordinator().flushPendingPushes()
        #expect(probe.manifests["a"]?.entries["book"]?.chapterID == 7)
        #expect(store.pendingPushBookIDs().isEmpty)
    }

    @Test func staleCoordinatorCannotCacheReplacementManifest() async throws {
        let probe = try ProgressCollections()
        defer { probe.cleanUp() }
        let first = probe.coordinator()
        probe.select("b")
        let saved = ReaderSavedProgress(chapterID: 9, progress: 0.5, updatedAt: .distantPast)
        probe.manifests["b"] = ReaderProgressManifest(entries: ["book": saved])
        probe.onLoad = { Issue.record("Stale reader accessed the replacement collection") }
        #expect(await first.resolved(bookID: "book") == nil)
        #expect(first.store?.load(bookID: "book") == nil)
    }

    @Test func transitionDuringLoadDiscardsManifest() async throws {
        let probe = try ProgressCollections()
        defer { probe.cleanUp() }
        let first = probe.coordinator()
        let lifecycle = probe.lifecycle
        let saved = ReaderSavedProgress(chapterID: 7, progress: 0.75, updatedAt: .distantPast)
        probe.manifests["a"] = ReaderProgressManifest(entries: ["book": saved])
        probe.onLoad = { #expect(lifecycle.beginTransition()) }
        #expect(await first.resolved(bookID: "book") == nil)
        #expect(first.store?.load(bookID: "book") == nil)
        try #require(lifecycle.current == nil)
        lifecycle.finishTransition()
    }

    @Test func delayedSaveCannotWriteToReplacementCollection() async throws {
        let probe = try ProgressCollections()
        defer { probe.cleanUp() }
        let first = probe.coordinator()
        let save = try #require(first.save(bookID: "book", chapterID: 7, progress: 0.75))
        probe.select("b")
        await save.value
        #expect(probe.manifests.isEmpty)
        #expect(first.store?.pendingPushBookIDs() == ["book"])

        probe.select("a")
        await first.flushPendingPushes()
        #expect(probe.manifests.isEmpty)
        await probe.coordinator().flushPendingPushes()
        #expect(probe.manifests["a"]?.entries["book"]?.progress == 0.75)
    }

    @Test func staleViewCannotReplaceNewerProgressAfterReturningToA() async throws {
        let probe = try ProgressCollections()
        defer { probe.cleanUp() }
        let stale = probe.coordinator()
        probe.select("b")
        probe.select("a")
        let current = probe.coordinator()
        await current.save(bookID: "book", chapterID: 2, progress: 0.6)?.value
        await stale.save(bookID: "book", chapterID: 1, progress: 0.1)?.value
        await current.flushPendingPushes()
        #expect(probe.manifests["a"]?.entries["book"]?.chapterID == 2)
    }

    @Test func unownedLegacyProgressStaysUnclaimed() async throws {
        let probe = try ProgressCollections()
        defer { probe.cleanUp() }
        let legacy = ReaderProgressStore(userDefaults: probe.defaults)
        legacy.save(bookID: "book", chapterID: 7, progress: 0.75)
        legacy.markPendingPush(bookID: "book")
        for id in [ProfileScope.defaultID, "b"] {
            probe.select(id)
            let reader = probe.coordinator()
            await reader.flushPendingPushes()
            #expect(await reader.resolved(bookID: "book") == nil)
        }
        #expect(probe.manifests.isEmpty)
        #expect(legacy.load(bookID: "book")?.chapterID == 7)
        #expect(legacy.pendingPushBookIDs() == ["book"])
    }

    @Test func recreatedProfileDoesNotInheritPendingProgress() async throws {
        let probe = try ProgressCollections()
        defer { probe.cleanUp() }
        let store = try #require(probe.coordinator().store)
        store.save(bookID: "book", chapterID: 7, progress: 0.75)
        store.markPendingPush(bookID: "book")
        probe.select("b")
        probe.select("a")
        let replacement = probe.coordinator(createdAt: Date(timeIntervalSinceReferenceDate: 1))
        await replacement.flushPendingPushes()
        #expect(await replacement.resolved(bookID: "book") == nil)
        #expect(probe.manifests.isEmpty)
    }
}

@MainActor
private final class ProgressCollections {
    private let suite: String
    let defaults: UserDefaults
    let lifecycle: CollectionLifecycle
    var manifests: [String: ReaderProgressManifest] = [:]
    var onLoad: (() -> Void)?

    init() throws {
        let name = UUID().uuidString
        suite = name
        let defaults = try #require(UserDefaults(suiteName: name))
        self.defaults = defaults
        defaults.set("a", forKey: ProfileScope.anchorKey)
        lifecycle = CollectionLifecycle { defaults.string(forKey: ProfileScope.anchorKey)! }
    }

    func cleanUp() { defaults.removePersistentDomain(forName: suite) }
    func select(_ id: String) {
        #expect(lifecycle.beginTransition())
        defaults.set(id, forKey: ProfileScope.anchorKey)
        lifecycle.finishTransition()
    }
    private var selected: String { defaults.string(forKey: ProfileScope.anchorKey)! }

    func coordinator(createdAt: Date = .distantPast) -> ReaderProgressCoordinator {
        withDependencies {
            $0.readerProgressSyncClient.loadManifest = { await self.load() }
            $0.readerProgressSyncClient.pushBookProgress = { id, payload in await self.push(id, payload) }
        } operation: {
            ReaderProgressCoordinator(userDefaults: defaults, lifecycle: lifecycle, profileCreatedAt: createdAt)
        }
    }

    private func load() -> ReaderProgressManifest? {
        onLoad?()
        return manifests[selected]
    }

    private func push(_ id: String, _ payload: ReaderSavedProgress) -> ReaderProgressManifest {
        let destination = selected
        var manifest = manifests[destination] ?? ReaderProgressManifest()
        manifest.entries[id] = payload
        manifests[destination] = manifest
        return manifest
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
