import Foundation
@testable import Tessera
import Testing

/// QA N1: opening a note and leaving it must not rewrite it. The editor compares against the note as opened
/// (split then joined), so that round trip has to be stable.
struct NoteEditorTests {
    @Test(arguments: ["Garage gym\n\nRubber floor, a second bench.", "Trailing space \nRest", "One line", ""])
    func openingAndLeavingChangesNothing(body: String) {
        let opened = NotesEditorCopy.split(body)
        let asOpened = NotesEditorCopy.join(heading: opened.heading, rest: opened.rest)
        let reopened = NotesEditorCopy.split(asOpened)
        #expect(NotesEditorCopy.join(heading: reopened.heading, rest: reopened.rest) == asOpened)
    }
}

/// QA N1 (second pass): the blank line after the heading survives a split and join.
struct NoteJoinTests {
    @Test func splitAndJoinAreExactInverses() {
        for body in ["Garage gym\n\nRubber floor, a second bench.", "One line", "Title\nRest\n\nMore"] {
            let parts = NotesEditorCopy.split(body)
            #expect(NotesEditorCopy.join(heading: parts.heading, rest: parts.rest) == body)
        }
    }
}

/// Research on NoteRow: a private note's row never shows or speaks its body.
struct PrivateNoteRowTests {
    @Test func aPrivateRowHasNoPreview() {
        let body = "Private note\nThe code is under the mat"
        #expect(NotesCopy.preview(of: body, isPrivate: true).isEmpty)
        #expect(NotesCopy.preview(of: body, isPrivate: false) == "The code is under the mat")
    }
}

/// A note left open: the line under the title is asked again as time passes, and each time it says the new age.
struct NoteAgeTests {
    @Test func theAgeFollowsTheClock() {
        let edited = Date(timeIntervalSince1970: 1_798_675_200)
        func age(_ seconds: TimeInterval) -> String {
            NotesCopy.context(count: 1, latest: edited, now: edited.addingTimeInterval(seconds))
        }
        #expect(age(30) == "One note, the latest just now")
        #expect(age(60) == "One note, the latest 1 minute ago")
        #expect(age(12 * 60) == "One note, the latest 12 minutes ago")
        #expect(age(13 * 60) == "One note, the latest 13 minutes ago")
    }
}
