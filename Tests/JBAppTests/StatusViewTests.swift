import SwiftUI
import UIKit
import XCTest
import JBCore
@testable import JBApp

final class StatusViewTests: XCTestCase {
    @MainActor
    func testHostedScreensCanLayOutAtCompactWidth() async throws {
        let item = PackageManifest(identifier: "example", name: "Example", version: "1", depends: ["base"])
        let base = PackageManifest(identifier: "base", name: "Base", version: "1")
        let url = try XCTUnwrap(URL(string: "https://example.org"))
        let index = RepositoryIndex(sourceURL: url, label: "Sample", packages: [base, item])
        let plan = try PackagePlan(requesting: ["example"], index: index)
        let views = [AnyView(StatusView()), AnyView(IPABrowser()), AnyView(BuildFeedback()), AnyView(PackageBrowser(firmware: .current())),
                     AnyView(PackageDetails(item: item)), AnyView(PlanDetails(plan: plan))]
        for view in views {
            let host = UIHostingController(rootView: view.environment(\.sizeCategory, .accessibilityExtraExtraLarge))
            host.loadViewIfNeeded()
            host.view.frame = CGRect(x: 0, y: 0, width: 320, height: 640)
            host.view.layoutIfNeeded()
            let size = host.sizeThatFits(in: host.view.bounds.size)
            XCTAssertTrue(size.width.isFinite && size.width > 0)
            XCTAssertTrue(size.height.isFinite && size.height > 0)
        }
    }

    @MainActor
    func testSampleIPAIconAndSummaryOnApple() async throws {
        let bundle = Bundle(for: StatusViewTests.self)
        let url = try XCTUnwrap(bundle.url(forResource: "Example", withExtension: "ipa"))
        let report = try await PackageInspector().inspectIPA(url)
        guard case .available(let data) = report.icon else { return XCTFail("Missing icon") }
        let image = try XCTUnwrap(UIImage(data: data))
        XCTAssertEqual(image.size.width, 120)
        let host = UIHostingController(rootView: List { AppSummary(app: report.app, icon: report.icon) })
        host.loadViewIfNeeded()
        XCTAssertGreaterThan(host.sizeThatFits(in: CGSize(width: 320, height: 640)).height, 0)
    }
}
