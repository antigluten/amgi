//
//  AppGroupTests.swift
//  AppCoreTests
//

import AppCore
import Testing

@Suite("App Group identifier resolution")
struct AppGroupTests {
    @Test func unsignedBundleUsesTheCanonicalGroup() {
        #expect(AppGroup.resolve(infoDictionary: nil) == AppGroup.canonicalIdentifier)
        #expect(AppGroup.resolve(infoDictionary: [:]) == AppGroup.canonicalIdentifier)
    }

    @Test func bundleShippedWithTheKeyResolvesToItsOwnEntry() {
        let info: [String: Any] = ["ALTAppGroups": ["group.com.amgiapp"]]
        #expect(AppGroup.resolve(infoDictionary: info) == "group.com.amgiapp")
    }

    @Test func sideloadedBundleResolvesTheRenamedGroup() {
        let info: [String: Any] = ["ALTAppGroups": ["group.other.app", "group.com.amgiapp.ABCDE12345"]]
        #expect(AppGroup.resolve(infoDictionary: info) == "group.com.amgiapp.ABCDE12345")
    }

    @Test func unrelatedOrMalformedEntriesFallBack() {
        #expect(AppGroup.resolve(infoDictionary: ["ALTAppGroups": ["group.other.app"]]) == AppGroup.canonicalIdentifier)
        #expect(AppGroup.resolve(infoDictionary: ["ALTAppGroups": "group.com.amgiapp.X"]) == AppGroup.canonicalIdentifier)
    }
}
