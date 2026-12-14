import AnkiClients
import AnkiKit
import Dependencies
import Foundation
import SwiftUI
import Testing
import UIKit
import WebKit
@testable import BrowseFeature
@testable import ReviewFeature

@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct LongCardTests {
    private func show(_ controller: UIViewController) throws -> UIWindow {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        window.isHidden = false
        window.layoutIfNeeded()
        return window
    }

    @Test(arguments: [false, true], [false, true])
    func wideMathRemainsReachable(top: Bool, display: Bool) async throws {
        try await withDependencies {
            $0.mediaClient.folderURL = { nil }
        } operation: {
            let equation = String(repeating: "x^2+", count: 48) + "z"
            let formula = display ? "\\[\(equation)\\]" : "\\(\\begin{aligned}a &amp;= \(equation) \\\\ b &amp;= 2\\end{aligned}\\)"
            let html = formula + String(repeating: "<p>line</p>", count: 100) + "<p id='end'>End</p>"
            let card = CardWebView(html: html, autoplayEnabled: false, contentAlignment: top ? .top : .center)
            let coordinator = card.makeCoordinator()
            let web = card.makeWebView(coordinator: coordinator)
            let controller = UIViewController()
            controller.view.addSubview(web)
            web.frame = CGRect(x: 0, y: 0, width: 375, height: 600)
            let window = try show(controller)
            defer {
                window.isHidden = true
                CardWebView.dismantleWebView(web, coordinator: coordinator)
            }
            card.updateWebView(web, coordinator: coordinator)
            let deadline = ContinuousClock.now.advanced(by: .seconds(10))
            while try await web.evaluateJavaScript("!!document.querySelector('mjx-math')") as? Bool != true {
                try #require(ContinuousClock.now < deadline)
                try await Task.sleep(for: .milliseconds(50))
            }
            let result = try await web.callAsyncJavaScript("""
                await document.fonts.ready;
                await new Promise(requestAnimationFrame);
                const frame = document.getElementById('qa');
                const math = frame.querySelector('mjx-math');
                const bounds = frame.getBoundingClientRect();
                const start = math.getBoundingClientRect();
                const overflow = getComputedStyle(frame).overflowX;
                frame.scrollLeft = frame.scrollWidth;
                await new Promise(requestAnimationFrame);
                const right = math.getBoundingClientRect().right;
                frame.scrollLeft = 0;
                const end = document.getElementById('end');
                end.scrollIntoView({ block: 'end' });
                await new Promise(requestAnimationFrame);
                const last = end.getBoundingClientRect();
                return {
                    wide: start.width > bounds.width,
                    scrollable: overflow === 'auto' || overflow === 'scroll',
                    leftVisible: start.left >= bounds.left - 1 && start.top >= 0,
                    rightVisible: right <= bounds.right + 1 && right > bounds.left,
                    endVisible: last.bottom <= innerHeight + 1 && last.top >= 0
                };
                """, arguments: [:], in: nil, contentWorld: .page)
            let checks = try #require(result as? [String: Bool])
            for (name, passed) in checks { #expect(passed, "\(name)") }
        }
    }

    @Test func editorCanChangeTheLastLine() async throws {
        let model = NoteEditorModel(note: NoteRecord(
            id: NoteID(1), guid: "g", mid: NotetypeID(1), mod: 0, flds: "", sfld: "", csum: 0
        ))
        model.fieldNames = ["Front", "Back"]
        model.fieldValues = [String(repeating: "A long line in a note<br>", count: 100) + "Last line", ""]
        let host = UIHostingController(rootView: NoteEditorContent(model: model))
        let window = try show(host)
        defer { window.isHidden = true }
        func findField(_ view: UIView) -> UITextView? {
            if let field = view as? UITextView, field.text.hasSuffix("Last line") { return field }
            for child in view.subviews {
                if let field = findField(child) { return field }
            }
            return nil
        }
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while findField(host.view) == nil {
            try #require(ContinuousClock.now < deadline)
            try await Task.sleep(for: .milliseconds(50))
        }
        let field = try #require(findField(host.view))
        field.layoutIfNeeded()
        try #require(field.isScrollEnabled && field.contentSize.height > field.bounds.height)
        field.selectedRange = NSRange(location: field.text.utf16.count, length: 0)
        field.scrollRangeToVisible(field.selectedRange)
        field.insertText(" edited")
        #expect(model.fieldValues.first?.hasSuffix("Last line edited") == true)
        while field.contentOffset.y <= 0 {
            try #require(ContinuousClock.now < deadline)
            try await Task.sleep(for: .milliseconds(50))
        }
    }
}
