import Security
import Testing
@testable import YTMKit
@testable import ytms

/// What fails takes back only itself, and never the account.
@MainActor
struct AccountFailureTests {
    /// A Keychain that wouldn't answer read as a session that had ended, and the account was signed out.
    @Test func aKeychainThatWontAnswerIsntAnEmptyOne() throws {
        #expect(try Keychain.isThere(errSecSuccess))
        #expect(try !Keychain.isThere(errSecItemNotFound))
        for status in [errSecAuthFailed, errSecUserCanceled, errSecInteractionNotAllowed] {
            #expect(throws: Keychain.Refused.self) { try Keychain.isThere(status) }
        }
    }

    /// A like YouTube refused took back every other made since.
    @Test func aRefusedLikeLeavesTheOthers() async {
        let account = Account()
        await account.rate("a", .like) { _, _ in
            await account.rate("b", .like) { _, _ in }
            throw YTMError.http(status: 500, message: "")
        }
        #expect(account.likedIDs == ["b"])
        #expect(account.problem != nil)
    }
}
