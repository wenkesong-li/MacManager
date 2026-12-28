import XCTest
@testable import MacCleanKit

final class ProjectStringsTests: AppLanguageTestCase {
    func testLicenseLinkPointsToTheProjectLicense() {
        XCTAssertEqual(MCConstants.licenseURL.absoluteString, "https://github.com/wenkesong-li/MacManager/blob/main/LICENSE")
    }

    private func allStrings() -> [String] {
        [ProjectStrings.guide, ProjectStrings.guideCaption, ProjectStrings.license, ProjectStrings.cleanTip]
    }

    /// German, French and Italian fall back to English and Traditional
    /// Chinese to Simplified when a key is missing, so each must differ,
    /// except where the right translation is spelled the same.
    func testEveryStringIsTranslatedInEveryLanguage() {
        let sameInTraditional: Set = [0] // 使用指南
        AppLanguage.current = .en
        let english = allStrings()
        AppLanguage.current = .zhHans
        let simplified = allStrings()
        for language in [AppLanguage.de, .fr, .it, .ru, .tr, .fa, .ko, .ja, .ptBR, .es] {
            AppLanguage.current = language
            for (index, translated) in allStrings().enumerated() {
                XCTAssertNotEqual(translated, english[index], "\(language): \(english[index])")
            }
        }
        AppLanguage.current = .zhHant
        for (index, translated) in allStrings().enumerated() where !sameInTraditional.contains(index) {
            XCTAssertNotEqual(translated, simplified[index], "zh-Hant: \(simplified[index])")
        }
    }
}
