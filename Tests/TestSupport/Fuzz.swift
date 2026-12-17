import Foundation

/// Made-up cases that can be made again: a test takes a seed as its argument, so a failure names it.
///
///     swift test --filter Fuzz                              # the same few cases every time, as in CI
///     YTMS_FUZZ_ROUNDS=500 swift test --filter Fuzz         # 500 new ones for each test
///     YTMS_FUZZ_SEED=1234 swift test --filter Fuzz          # the one a failure named
struct Fuzz: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    static func seeds(_ count: Int) -> [UInt64] {
        let environment = ProcessInfo.processInfo.environment
        if let seed = environment["YTMS_FUZZ_SEED"].flatMap(UInt64.init) { return [seed] }
        if let rounds = environment["YTMS_FUZZ_ROUNDS"].flatMap(Int.init) {
            return (0..<rounds).map { _ in .random(in: 1000..<1_000_000_000) }
        }
        return (1...UInt64(count)).map(\.self)
    }

    /// SplitMix64.
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }

    mutating func pick<T>(_ choices: [T]) -> T { choices[Int.random(in: 0..<choices.count, using: &self)] }
    mutating func int(_ range: ClosedRange<Int>) -> Int { .random(in: range, using: &self) }
    /// True `percent` times in a hundred.
    mutating func chance(_ percent: Int) -> Bool { int(1...100) <= percent }
}
