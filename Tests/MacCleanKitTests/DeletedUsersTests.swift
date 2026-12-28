import XCTest
import Foundation
@testable import MacCleanKit

final class DeletedUsersTests: XCTestCase {

    // MARK: - isResidualHomeFolder

    func testActiveUserNotFlagged() {
        XCTAssertFalse(
            DeletedUsersCategory.isResidualHomeFolder(name: "localuser", activeUsers: ["localuser", "guest"])
        )
    }

    func testInactiveUserFlagged() {
        XCTAssertTrue(
            DeletedUsersCategory.isResidualHomeFolder(name: "deleted_user", activeUsers: ["localuser"])
        )
    }

    func testSharedFolderNeverFlagged() {
        XCTAssertFalse(
            DeletedUsersCategory.isResidualHomeFolder(name: "Shared", activeUsers: ["localuser"])
        )
    }

    func testLocalizedFolderNeverFlagged() {
        XCTAssertFalse(
            DeletedUsersCategory.isResidualHomeFolder(name: ".localized", activeUsers: ["localuser"])
        )
    }

    func testGuestFolderNeverFlagged() {
        XCTAssertFalse(
            DeletedUsersCategory.isResidualHomeFolder(name: "Guest", activeUsers: [])
        )
    }

    func testHiddenFolderNeverFlagged() {
        XCTAssertFalse(
            DeletedUsersCategory.isResidualHomeFolder(name: ".hidden", activeUsers: [])
        )
        XCTAssertFalse(
            DeletedUsersCategory.isResidualHomeFolder(name: ".DS_Store", activeUsers: [])
        )
    }

    func testEmptyActiveUsersFlagsRealLookingNames() {
        XCTAssertTrue(
            DeletedUsersCategory.isResidualHomeFolder(name: "localuser", activeUsers: [])
        )
    }

    // MARK: - parseDsclOutput

    func testParseDsclTypical() {
        let output = """
        _amavisd
        _analyticsd
        _appleevents
        _appstore
        daemon
        localuser
        nobody
        root
        """
        let users = DeletedUsersCategory.parseDsclOutput(output)
        XCTAssertTrue(users.contains("localuser"))
        XCTAssertTrue(users.contains("daemon"))
        XCTAssertTrue(users.contains("nobody"))
        XCTAssertTrue(users.contains("root"))
        // Underscore-prefixed entries dropped
        XCTAssertFalse(users.contains("_amavisd"))
        XCTAssertFalse(users.contains("_analyticsd"))
    }

    func testParseDsclWithBlankLines() {
        let output = "\nlocaluser\n\nadmin\n\n"
        let users = DeletedUsersCategory.parseDsclOutput(output)
        XCTAssertEqual(users, ["localuser", "admin"])
    }

    func testParseDsclEmpty() {
        XCTAssertEqual(DeletedUsersCategory.parseDsclOutput(""), [])
    }

    func testParseDsclWhitespaceOnly() {
        XCTAssertEqual(DeletedUsersCategory.parseDsclOutput("   \n  \n"), [])
    }

    func testParseDsclTrimsWhitespace() {
        let output = "  localuser  \n   admin\n"
        let users = DeletedUsersCategory.parseDsclOutput(output)
        XCTAssertTrue(users.contains("localuser"))
        XCTAssertTrue(users.contains("admin"))
    }
}
