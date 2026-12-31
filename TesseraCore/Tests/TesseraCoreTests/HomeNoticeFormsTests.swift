import Foundation
@testable import TesseraCore
import Testing

/// What the board says when a notice is wider than its row: the name whole, or what it is, never half a name.
struct HomeNoticeFormsTests {
    private func forms(_ text: String, _ app: AppID?, key: String? = nil) -> [String] {
        let clause = HomeSentence.Clause(app: app, sentence: LandingSentence(text: text, key: key), opens: .app(.notes))
        return HomeNotice(clause: clause, time: nil, target: app.map { .room($0) } ?? .today).forms.map(\.text)
    }

    @Test func aNameIsSaidWholeOrNotAtAll() {
        #expect(forms("Stretch & mobility at 12:05 pm", nil) == [
            "Stretch & mobility at 12:05 pm", "Stretch & mobility", "To do at 12:05 pm", "To do",
        ])
        #expect(forms("Chest and arms at 6:25 pm, bench press first", .training) == [
            "Chest and arms at 6:25 pm, bench press first", "Chest and arms at 6:25 pm", "Chest and arms",
            "Workout at 6:25 pm, bench press first", "Workout at 6:25 pm", "Workout",
        ])
    }

    @Test func aNameWithACommaOrAnAtStaysWhole() {
        #expect(Array(forms("Rice, beans and eggs tonight, 4 to get", .kitchen).prefix(3)) == [
            "Rice, beans and eggs tonight, 4 to get", "Rice, beans and eggs tonight", "Rice, beans and eggs",
        ])
        #expect(forms("Meet Sam at the park at 5 pm", nil)[1] == "Meet Sam at the park")
    }

    @Test func foodForTodayKeepsItsDay() {
        #expect(forms("Mushrooms, use it today", .kitchen) == [
            "Mushrooms, use it today", "Mushrooms today", "Mushrooms", "Food, use it today", "Food today", "Food",
        ])
        #expect(forms("Rice goes out today", .kitchen)[1] == "Rice today")
    }

    @Test func noFormEndsOnACommaOrASmallWord() {
        let lines: [(String, AppID?)] = [
            ("Stretch & mobility at 12 pm", .routines), ("Trip packing, 6 left", .lists), (
                "Rent is due Friday",
                .money
            ),
            ("Journal, 22 days, usually 7 am", .routines), ("Groceries, 4 to get", .kitchen), ("3 left today", nil),
            ("Your note on Chest and arms", .notes), ("Weekend, edited at 5:58 pm", .notes), ("Private", .training),
        ]
        for (text, app) in lines {
            let all = forms(text, app)
            #expect(all.first == text)
            for form in all {
                let last = form.split(separator: " ").last.map(String.init) ?? ""
                #expect(!["&", "and", "at", "is", "on"].contains(last) && !last.hasSuffix(","), "\(form)")
            }
        }
        #expect(forms("Your note on Chest and arms", .notes).last == "Your note")
    }

    @Test func theNameKeepsItsColor() {
        let clause = HomeSentence.Clause(
            app: .training,
            sentence: LandingSentence(text: "Push day at 6 pm", key: "Push day"),
            opens: .app(.training)
        )
        let forms = HomeNotice(clause: clause, time: nil, target: .room(.training)).forms
        #expect(forms[1].keyWord == 0 ..< 8 && forms.last?.keyWord == 0 ..< 7)
    }
}
