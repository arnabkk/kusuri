import Foundation

/// What the user pressed on the reminder card.
public enum DoseResponse: Equatable {
    case taken
    case snoozed
    /// The reason is optional; Skip never asks for one.
    case skipped(SkipReason?)
}

public enum RecordDoseResponseError: Error, Equatable {
    /// No pending dose has this ID: it was already answered or marked Missed.
    case notPending
    /// Snooze was pressed after the last reminder, so there is nothing to snooze to.
    /// The card stays up until the dose is answered or becomes Missed.
    case noRemindersLeft
}

/// The result of recording a response.
public struct DoseResponseResult: Equatable {
    /// The dose as it was saved.
    public let event: DoseEvent
    /// When the card should come back. Only set for Snooze.
    public let remindAgainAt: Date?
}

/// Use case: the user answered one dose on the reminder card.
///
/// - Taken / Skip: the dose is answered and saved with the time it was answered.
///   If the window had already ended (e.g. the Mac was asleep), it is flagged `loggedLate`.
/// - Snooze: the dose stays pending; the card comes back at the next reminder time
///   from `Escalation`. Snoozing never moves the Missed deadline.
///
/// Each dose is answered on its own, including overlapping doses of the same
/// medication (decision 2026-11-28).
public struct RecordDoseResponse {
    private let doses: DoseRepository
    private let clock: Clock

    public init(doses: DoseRepository, clock: Clock) {
        self.doses = doses
        self.clock = clock
    }

    @discardableResult
    public func execute(eventID: UUID, response: DoseResponse) throws -> DoseResponseResult {
        guard var event = try doses.pendingEvents().first(where: { $0.id == eventID }) else {
            throw RecordDoseResponseError.notPending
        }
        let now = clock.now()

        switch response {
        case .snoozed:
            guard let next = Escalation.nextReminder(after: now, scheduledAt: event.scheduledAt) else {
                throw RecordDoseResponseError.noRemindersLeft
            }
            event.snoozeCount += 1
            try doses.save([event])
            return DoseResponseResult(event: event, remindAgainAt: next)

        case .taken:
            event.status = .taken
            event.skipReason = nil

        case .skipped(let reason):
            event.status = .skipped
            event.skipReason = reason
        }

        event.answeredAt = now
        event.loggedLate = now >= Escalation.missedAt(event.scheduledAt)
        try doses.save([event])
        return DoseResponseResult(event: event, remindAgainAt: nil)
    }
}