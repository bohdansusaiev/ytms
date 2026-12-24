import Testing
@testable import YTMKit

@Suite struct ChallengeMemoryTests {
    /// The player script is 8 MB in memory: once it has given its answers' functions, it isn't kept beside them.
    @Test func theScriptIsNotKept() throws {
        let context = try ChallengeSolver.solvers("_result.n = (value) => value + '!';")
        let result = context.objectForKeyedSubscript("_result")
        #expect(result?.objectForKeyedSubscript("n").call(withArguments: ["a"])?.toString() == "a!")
        #expect(context.objectForKeyedSubscript("_code")?.isNull == true)
    }
}
