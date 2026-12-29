import Testing
@testable import SoulStream

struct SoulSyncFailureReasonPreviewTests {
    @Test func leavesShortReasonsUnchanged() {
        let reason = "No matching track found."
        #expect(SoulSyncFailureReasonPreview.text(reason, expanded: false) == reason)
        #expect(SoulSyncFailureReasonPreview.text(reason, expanded: true) == reason)
    }

    @Test func truncatesLongReasonsToTheNamedLimit() {
        let reason = String(repeating: "a", count: SoulSyncFailureReasonPreview.characterLimit + 12)
        let preview = SoulSyncFailureReasonPreview.text(reason, expanded: false)
        #expect(preview == String(repeating: "a", count: SoulSyncFailureReasonPreview.characterLimit) + "…")
        #expect(SoulSyncFailureReasonPreview.text(reason, expanded: true) == reason)
        #expect(SoulSyncFailureReasonPreview.characterLimit == 128)
    }
}
