import Foundation
import Testing
@testable import AltoolsCore

@Suite struct CalculatorTests {
  @Test(arguments: [
    ("1+2*3", 7.0), ("(1+2)*3", 9.0), ("2^3^2", 512.0), ("-2^2", -4.0),
    ("10 % 3", 1.0), ("2^-1", 0.5), ("sqrt(16)+1", 5.0), ("1,000 * 2", 2000.0), ("3×4÷2", 6.0),
  ])
  func evaluates(input: String, expected: Double) {
    #expect(Calculator.evaluate(input) == expected)
  }

  @Test(arguments: ["1+", "(1+2", "2 3", "foo(2)", "1/0", "hello", ""])
  func rejectsIncompleteOrNonFinite(input: String) {
    #expect(Calculator.evaluate(input) == nil)
  }

  @Test func looksLikeExpressionIgnoresBareNumbersAndWords() {
    #expect(!Calculator.looksLikeExpression("2024"))
    #expect(!Calculator.looksLikeExpression("safari"))
    #expect(!Calculator.looksLikeExpression("-5"))
    #expect(Calculator.looksLikeExpression("2+2"))
    #expect(Calculator.looksLikeExpression("sqrt(2)"))
  }

  @Test func formatsIntegersWithoutDecimals() {
    #expect(Calculator.format(42) == "42")
    #expect(Calculator.format(0.1 + 0.2) == "0.3")
  }
}

@Suite struct FuzzyMatchTests {
  @Test func prefixBeatsScattered() throws {
    let prefix = try #require(FuzzyMatch.score("saf", "Safari"))
    let scattered = try #require(FuzzyMatch.score("saf", "System Information Files"))
    #expect(prefix > scattered)
  }

  @Test func wordStartsMatch() {
    #expect(FuzzyMatch.score("vsc", "Visual Studio Code") != nil)
  }

  @Test func outOfOrderDoesNotMatch() {
    #expect(FuzzyMatch.score("fas", "Safari") == nil)
  }
}

@Suite struct TextTransformTests {
  @Test func base64RoundTrip() throws {
    let encoded = try TextTransform.base64Encode.apply("你好 hi")
    #expect(try TextTransform.base64Decode.apply(encoded) == "你好 hi")
  }

  @Test func base64DecodeAcceptsMissingPadding() throws {
    #expect(try TextTransform.base64Decode.apply("aGk") == "hi")
  }

  @Test func invalidInputThrows() {
    #expect(throws: TextTransformError.self) { try TextTransform.base64Decode.apply("@@@") }
    #expect(throws: TextTransformError.self) { try TextTransform.jsonPretty.apply("{bad") }
  }

  @Test func urlEncodeEscapesQuerySeparators() throws {
    #expect(try TextTransform.urlEncode.apply("a&b=c d") == "a%26b%3Dc%20d")
  }

  @Test func detectsCJK() {
    #expect(TextTransform.isMostlyCJK("今天天气不错"))
    #expect(!TextTransform.isMostlyCJK("The weather is nice"))
  }
}

@Suite struct AICommandTests {
  @Test func claudeQuickModeSkipsUserSettingsAndTools() {
    let args = AICommand.arguments(for: AIRequest(provider: .claude, mode: .quick, prompt: "-hi", toolPolicy: .full))
    #expect(args.contains("--no-session-persistence"))
    #expect(!args.contains("bypassPermissions"))
    #expect(Array(args.suffix(2)) == ["--", "-hi"])
  }

  @Test func claudeAgentAddsAllowedToolsExceptWhenFull() {
    let edits = AICommand.arguments(for: AIRequest(provider: .claude, mode: .agent, prompt: "x", toolPolicy: .acceptEdits,
                                                   allowedTools: ["Bash(python3:*)", "WebFetch"]))
    #expect(edits.contains("Bash(python3:*)"))
    #expect(edits.firstIndex(of: "--allowedTools")! < edits.firstIndex(of: "--")!)
    let full = AICommand.arguments(for: AIRequest(provider: .claude, mode: .agent, prompt: "x", toolPolicy: .full, allowedTools: ["WebFetch"]))
    #expect(!full.contains("--allowedTools"))
    let quick = AICommand.arguments(for: AIRequest(provider: .claude, mode: .quick, prompt: "x", allowedTools: ["WebFetch"]))
    #expect(!quick.contains("WebFetch"))
  }

  @Test func claudeAgentResumes() {
    let args = AICommand.arguments(for: AIRequest(provider: .claude, mode: .agent, prompt: "x", toolPolicy: .acceptEdits, resumeSessionID: "s1"))
    #expect(args.contains("acceptEdits"))
    #expect(args.firstIndex(of: "--resume").map { args[$0 + 1] } == "s1")
  }

  @Test func codexResumeUsesConfigOverrideInsteadOfSandboxFlag() {
    let args = AICommand.arguments(for: AIRequest(provider: .codex, mode: .agent, prompt: "x", toolPolicy: .full, resumeSessionID: "t1"))
    #expect(Array(args.prefix(2)) == ["exec", "resume"])
    #expect(!args.contains("-s"))
    #expect(args.contains("sandbox_mode=\"danger-full-access\""))
    #expect(Array(args.suffix(3)) == ["--", "t1", "x"])
  }
}

@Suite struct StreamParserTests {
  @Test func claudeTextComesFromDeltasOnly() {
    var parser = ClaudeStreamParser()
    let delta = #"{"type":"stream_event","session_id":"s","parent_tool_use_id":null,"event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"hi"}}}"#
    let full = #"{"type":"assistant","message":{"content":[{"type":"text","text":"hi"}]}}"#
    #expect(parser.parse(line: delta) == [.session("s"), .text("hi")])
    #expect(parser.parse(line: full) == [])
  }

  @Test func claudeToolUseAndError() {
    var parser = ClaudeStreamParser()
    let tool = #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":{"command":"ls"}}]}}"#
    let error = #"{"type":"result","is_error":true,"result":"boom"}"#
    #expect(parser.parse(line: tool) == [.tool(name: "Bash", detail: "ls")])
    #expect(parser.parse(line: error) == [.error("boom")])
  }

  @Test func codexEvents() {
    var parser = CodexStreamParser()
    #expect(parser.parse(line: #"{"type":"thread.started","thread_id":"t"}"#) == [.session("t")])
    #expect(parser.parse(line: #"{"type":"error","message":"Reconnecting... 1/5"}"#) == [])
    #expect(parser.parse(line: #"{"type":"item.completed","item":{"type":"agent_message","text":"a"}}"#) == [.text("a")])
    #expect(parser.parse(line: #"{"type":"item.completed","item":{"type":"agent_message","text":"b"}}"#) == [.text("\n\nb")])
    #expect(parser.parse(line: #"{"type":"turn.failed","error":{"message":"403"}}"#) == [.error("403")])
  }
}

@Suite struct MarkdownBlockTests {
  @Test func parsesBlocks() {
    let md = "# Title\nIntro line\n\n- one\n  - nested\n2. two\n> quote\n```swift\nlet x = 1\n```"
    #expect(MarkdownBlock.parse(md) == [
      .heading(1, "Title"), .paragraph("Intro line"),
      .bullet(marker: "•", text: "one", indent: 0), .bullet(marker: "•", text: "nested", indent: 1),
      .bullet(marker: "2.", text: "two", indent: 0), .quote("quote"),
      .code(language: "swift", code: "let x = 1"),
    ])
  }

  @Test func unterminatedFenceStillRendersAsCode() {
    #expect(MarkdownBlock.parse("```\nabc") == [.code(language: "", code: "abc")])
  }

  @Test func hashWithoutSpaceIsNotHeading() {
    #expect(MarkdownBlock.parse("#hashtag\n1.5 is a number") == [.paragraph("#hashtag\n1.5 is a number")])
  }
}

@Suite struct PunchClockTests {
  private var calendar: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
    return c
  }

  /// 2026-12-08 is a Tuesday; 2026-12-12 a Saturday.
  private func date(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
  }

  private func due(_ day: Int, _ hour: Int, _ minute: Int, confirmed: Set<String> = []) -> PunchClock.Shift? {
    PunchClock.due(at: date(day, hour, minute), schedule: .standard, confirmed: confirmed, calendar: calendar)
  }

  @Test(arguments: [
    (8, 59, nil), (9, 0, PunchClock.Shift.clockIn), (9, 39, .clockIn), (9, 40, nil),
    (12, 0, nil), (17, 59, nil), (18, 0, .clockOut), (19, 59, .clockOut), (20, 0, nil),
  ] as [(Int, Int, PunchClock.Shift?)])
  func windowsOnAWorkday(hour: Int, minute: Int, expected: PunchClock.Shift?) {
    #expect(due(8, hour, minute) == expected)
  }

  @Test func weekendNeverDue() {
    #expect(due(12, 9, 10) == nil)
    #expect(due(12, 18, 30) == nil)
  }

  @Test func confirmedShiftStopsOnlyThatShiftThatDay() {
    let confirmed: Set = [PunchClock.key(.clockIn, on: date(8, 9, 5), calendar: calendar)]
    #expect(confirmed == ["2026-12-08|in"])
    #expect(due(8, 9, 10, confirmed: confirmed) == nil)
    #expect(due(8, 18, 10, confirmed: confirmed) == .clockOut)
    #expect(due(9, 9, 10, confirmed: confirmed) == .clockIn)
  }

  @Test func emptyOrReversedWindowNeverMatches() {
    #expect(!PunchClock.Window(start: 600, end: 600).contains(minute: 600))
    #expect(!PunchClock.Window(start: 1200, end: 60).contains(minute: 1300))
  }

  @Test func formatsMinutes() {
    #expect(PunchClock.format(minute: 580) == "09:40")
    #expect(PunchClock.format(minute: 1200) == "20:00")
  }

  @Test func historyGroupsByLocalDayNewestFirst() {
    let records = [
      PunchClock.Record(shift: .clockIn, at: date(8, 9, 12)),
      PunchClock.Record(shift: .clockOut, at: date(8, 18, 42)),
      PunchClock.Record(shift: .clockOut, at: date(9, 19, 5)),
      // Still the 9th in UTC: grouping must use the calendar's time zone.
      PunchClock.Record(shift: .clockIn, at: date(10, 0, 30)),
    ]
    let days = PunchClock.days(records, calendar: calendar)
    #expect(days.map(\.day) == [10, 9, 8].map { date($0, 0, 0) })
    #expect(days[0].clockIn == date(10, 0, 30) && days[0].clockOut == nil && days[0].worked == nil)
    #expect(days[1].clockIn == nil && days[1].clockOut == date(9, 19, 5))
    #expect(days[2].worked == TimeInterval(9 * 3600 + 30 * 60))
  }

  @Test func historyKeepsEarliestInAndLatestOut() {
    let records = [
      PunchClock.Record(shift: .clockIn, at: date(8, 9, 20)),
      PunchClock.Record(shift: .clockIn, at: date(8, 9, 5)),
      PunchClock.Record(shift: .clockOut, at: date(8, 18, 5)),
      PunchClock.Record(shift: .clockOut, at: date(8, 19, 0)),
    ]
    let day = PunchClock.days(records, calendar: calendar)[0]
    #expect(day.clockIn == date(8, 9, 5))
    #expect(day.clockOut == date(8, 19, 0))
  }

  @Test func recordsRoundTripThroughJSON() throws {
    let records = [PunchClock.Record(shift: .clockOut, at: date(8, 18, 42))]
    let decoded = try JSONDecoder().decode([PunchClock.Record].self, from: JSONEncoder().encode(records))
    #expect(decoded == records)
  }
}
