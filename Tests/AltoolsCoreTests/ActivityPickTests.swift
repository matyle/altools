import Testing
@testable import AltoolsCore

@Suite struct ActivityPickTests {
  private let both = ["music", "markets"]

  @Test func withoutAPickTheCallerChooses() {
    #expect(ActivityPick<String>().source(in: both) == nil)
  }

  @Test func stepsWrapAroundBothWays() {
    var pick = ActivityPick<String>()
    let live = ["music", "markets", "battery"]
    pick.step(1, from: "music", in: live)
    #expect(pick.source(in: live) == "markets")
    pick.step(1, from: "battery", in: live)
    #expect(pick.source(in: live) == "music")
    pick.step(-1, from: "music", in: live)
    #expect(pick.source(in: live) == "battery")
  }

  @Test func stepNeedsTwoLiveSourcesAndALiveCurrentOne() {
    var pick = ActivityPick<String>()
    pick.step(1, from: "music", in: ["music"])
    pick.step(1, from: "gone", in: both)
    pick.step(1, from: nil, in: both)
    #expect(pick.chosen == nil)
  }

  @Test func aPickHoldsWheneverItsSourceIsLive() {
    var pick = ActivityPick<String>()
    pick.step(1, from: "music", in: both)
    #expect(pick.source(in: ["music"]) == nil)
    #expect(pick.source(in: both) == "markets")
  }

  @Test func anUrgentSourceStartingAfterThePickComesForwardUntilItEnds() {
    var pick = ActivityPick<String>()
    pick.step(1, from: "music", in: both)
    let withMeeting = ["meeting"] + both
    pick.update(urgent: ["meeting"], live: withMeeting)
    #expect(pick.source(in: withMeeting) == "meeting")
    pick.update(urgent: ["meeting"], live: withMeeting)
    #expect(pick.source(in: withMeeting) == "meeting")
    pick.update(urgent: [], live: both)
    #expect(pick.interruption == nil)
    #expect(pick.source(in: both) == "markets")
  }

  @Test func steppingDismissesTheInterruptionForGood() {
    var pick = ActivityPick<String>()
    pick.step(1, from: "music", in: both)
    let live = ["meeting"] + both
    pick.update(urgent: ["meeting"], live: live)
    pick.step(1, from: "meeting", in: live)
    #expect(pick.source(in: live) == "music")
    pick.update(urgent: ["meeting"], live: live)
    #expect(pick.source(in: live) == "music")
  }

  @Test func anUrgentSourceAlreadyLiveAtThePickDoesNotInterrupt() {
    var pick = ActivityPick<String>()
    let live = ["sensors"] + both
    pick.update(urgent: ["sensors"], live: live)
    pick.step(1, from: "sensors", in: live)
    pick.update(urgent: ["sensors"], live: live)
    #expect(pick.source(in: live) == "music")
  }

  @Test func anUrgentSourceThatComesBackInterruptsAgain() {
    var pick = ActivityPick<String>()
    let live = ["sensors"] + both
    pick.step(1, from: "music", in: both)
    pick.update(urgent: ["sensors"], live: live)
    pick.update(urgent: [], live: both)
    pick.update(urgent: ["sensors"], live: live)
    #expect(pick.source(in: live) == "sensors")
  }

  @Test func withoutAPickNothingIsMarkedAsAnInterruption() {
    var pick = ActivityPick<String>()
    pick.update(urgent: ["meeting"], live: ["meeting", "music"])
    #expect(pick.interruption == nil)
  }
}
