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
        let views = [AnyView(StatusView()), AnyView(PackageBrowser(firmware: .current())),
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
}
