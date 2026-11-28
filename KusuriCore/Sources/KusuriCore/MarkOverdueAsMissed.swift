import Foundation

/// Use case: pending doses whose 60-minute window has ended become Missed.
///
/// The app runs this on a timer and when the Mac wakes. It:
/// 1. marks every overdue pending dose as Missed and saves them in one go,
/// 2. takes down the reminder card for any time slot with nothing left pending,
/// 3. returns the newly Missed doses, ready for the batch update screen.
///
/// Missed is only a log entry. Kusuri never suggests taking a missed dose late.
public struct MarkOverdueAsMissed {
    private let doses: DoseRepository
    private let medications: MedicationRepository
    private let presenter: ReminderPresenter
    private let clock: Clock

    public init(
        doses: DoseRepository,
        medications: MedicationRepository,
        presenter: ReminderPresenter,
        clock: Clock
    ) {
        self.doses = doses
        self.medications = medications
        self.presenter = presenter
        self.clock = clock
    }

    /// Returns the doses that were just marked Missed, oldest first.
    @discardableResult
    public func execute() throws -> [ReminderItem] {
        var pending = try doses.pendingEvents()
        let changed = Escalation.markMissed(&pending, at: clock.now())
        guard !changed.isEmpty else { return [] }

        try doses.save(changed)

        // Hide a slot's card only once none of its doses are still pending.
        let affectedSlots = Set(changed.map(\.scheduledAt))
        let stillPendingSlots = Set(pending.filter { $0.status == .pending }.map(\.scheduledAt))
        for slot in affectedSlots.subtracting(stillPendingSlots).sorted() {
            presenter.hideReminder(scheduledAt: slot)
        }

        // A dose whose medication was deleted is still logged as Missed,
        // but has nothing to show on screen.
        let byID = Dictionary(
            try medications.allMedications().map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        return changed
            .sorted { $0.scheduledAt < $1.scheduledAt }
            .compactMap { event in
                byID[event.medicationID].map { ReminderItem(event: event, medication: $0) }
            }
    }
}