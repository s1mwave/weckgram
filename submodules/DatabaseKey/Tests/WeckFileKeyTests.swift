import Foundation
import XCTest
@testable import DatabaseKey

final class WeckFileKeyTests: XCTestCase {
    private var rootPath = ""

    override func setUpWithError() throws {
        self.rootPath = NSTemporaryDirectory() + "weck-file-key-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: self.rootPath, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(atPath: self.rootPath)
    }

    func testAFreshInstallKeepsItsKeyInTheFile() throws {
        let files = DatabaseKeyFiles(rootPath: self.rootPath)
        let result = try XCTUnwrap(weckCreateFileKey(files: files, log: { _ in }))
        guard case let .key(key) = result else {
            return XCTFail("no key")
        }
        XCTAssertEqual(files.read(), .bytes(key.key + key.salt))
        XCTAssertNil(weckCreateFileKey(files: files, log: { _ in }))
    }

    func testNoKeyIsCreatedBesideAnEncryptedDatabase() throws {
        let directory = self.rootPath + "/account-1/postbox/db"
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        try Data(repeating: 1, count: 100).write(to: URL(fileURLWithPath: directory + "/db_sqlite"))
        let files = DatabaseKeyFiles(rootPath: self.rootPath)
        XCTAssertNil(weckCreateFileKey(files: files, log: { _ in }))
        XCTAssertEqual(files.read(), .absent)
    }
}
