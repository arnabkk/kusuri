import Foundation
import Testing
@testable import KusuriCore

/// Tests for the reminder timing rules in `Escalation.swift`.
/// Times are written as minutes after the dose was due, to match docs/escalation.md.
struct EscalationTests {
    /// A fixed due time, so the tests never depend on the real clock.
    let due = Date(timeIntervalSince1970: 1_700_000_000)

    func minutes(_ m: Double) -> Date {
        due.addingTimeInterval(m * 60)
    }

    func pendingDose(dueAt scheduledAt: Date, medicationID: UUID = UUID()) -> DoseEvent {
        DoseEvent(medicationID: medicationID, scheduledAt: scheduledAt)
    }

    // MARK: - Reminder timeline

    @Test func remindersEveryFiveMinutesThenEveryTen() {
        #expect(Escalation.reminderOffsets == [0, 5, 10, 15, 20, 25, 30, 40, 50])
    }

    @Test func reminderTimesStartAtTheDueTime() {
        let times = Escalation.reminderTimes(for: due)
        #expect(times.first == due)
        #expect(times.last == minutes(50))
        #expect(times.count == 9)
    }

    @Test func doseIsMissedSixtyMinutesAfterItWasDue() {
        #expect(Escalation.missedAt(due) == minutes(60))
    }

    // MARK: - Next reminder and snoozing

    @Test func snoozingDoesNotResetTheTimeline() {
        // Snoozed at 0:12, the card comes back at 0:15, not 0:12 plus a fixed snooze length.
        #expect(Escalation.nextReminder(after: minutes(12), scheduledAt: due) == minutes(15))
    }

    @Test func snoozingAfterThirtyMinutesUsesTenMinuteSteps() {
        #expect(Escalation.nextReminder(after: minutes(35), scheduledAt: due) == minutes(40))
    }

    @Test func reminderExactlyNowIsNotRepeated() {
        // At exactly 0:05 the 0:05 reminder has already fired, so the next one is 0:10.
        #expect(Escalation.nextReminder(after: minutes(5), scheduledAt: due) == minutes(10))
    }

    @Test func noRemindersAfterTheLastOne() {
        #expect(Escalation.nextReminder(after: minutes(50), scheduledAt: due) == nil)
        #expect(Escalation.nextReminder(after: minutes(59), scheduledAt: due) == nil)
    }

    // MARK: - Missed

    @Test func pendingDoseIsNotMissedBeforeTheDeadline() {
        let dose = pendingDose(dueAt: due)
        #expect(!Escalation.isMissed(dose, at: minutes(59.99)))
    }

    @Test func pendingDoseIsMissedAtTheDeadline() {
        let dose = pendingDose(dueAt: due)
        #expect(Escalation.isMissed(dose, at: minutes(60)))
    }

    @Test func answeredDoseIsNeverMissed() {
        var dose = pendingDose(dueAt: due)
        dose.status = .taken
        #expect(!Escalation.isMissed(dose, at: minutes(120)))
    }

    @Test func markMissedOnlyChangesOverduePendingDoses() {
        var taken = pendingDose(dueAt: due)
        taken.status = .taken
        let overdue = pendingDose(dueAt: due)
        let notYetDue = pendingDose(dueAt: minutes(30))
        var events = [taken, overdue, notYetDue]

        let changed = Escalation.markMissed(&events, at: minutes(60))

        #expect(changed.map(\.id) == [overdue.id])
        #expect(events[0].status == .taken)
        #expect(events[1].status == .missed)
        #expect(events[2].status == .pending)
    }

    // MARK: - Overlapping doses (decision 2026-11-28)

    @Test func overlappingDosesOfTheSameMedicationKeepTheirOwnClocks() {
        // Two doses of the same medication, due 20 minutes apart, both unanswered.
        let medicationID = UUID()
        let first = pendingDose(dueAt: due, medicationID: medicationID)
        let second = pendingDose(dueAt: minutes(20), medicationID: medicationID)
        var events = [first, second]

        // When the second comes due, the first is still pending, not auto-Missed.
        #expect(Escalation.markMissed(&events, at: minutes(20)).isEmpty)

        // At 1:00 only the first has run out of time.
        let changed = Escalation.markMissed(&events, at: minutes(60))
        #expect(changed.map(\.id) == [first.id])
        #expect(events[1].status == .pending)

        // At 1:20 the second runs out too.
        #expect(Escalation.markMissed(&events, at: minutes(80)).map(\.id) == [second.id])
    }
}