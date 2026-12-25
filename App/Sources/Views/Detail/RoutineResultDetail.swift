import PocketdKit
import SwiftUI

/// A routine's result, as a detail page: B3's `RoutineResultView`, given the
/// composer every detail page ends in.
///
/// Only the question is decided here. The page itself — the name, when it
/// ran, what it said, the runs before — is B3's, and is not drawn twice.
struct RoutineResultDetail: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator

    let taskID: UUID

    var body: some View {
        RoutineResultView(
            taskID: taskID,
            composer: PageQuestion.composer(question, topic: .routine(taskID), navigator: navigator, model: model)
        )
    }

    /// The question that follows on from what this routine reports.
    private var question: OfferedQuestion {
        .after(model.scheduledTasks.first { $0.id == taskID }.flatMap(RoutineTemplate.matching))
    }
}
