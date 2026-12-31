import SwiftUI
import TesseraCore

/// Notes v0 (M2 slice 10): a page of plain-text notes, newest edit first, with a writing line at the top.
/// Rows are paint-and-hairline, not cards; opening one zooms out of its row into the editor.
///
/// Entry point: present `NotesView()` (it brings its own navigation), or launch with `-notes` in DEBUG.
struct NotesView: View {
    @Environment(AppModel.self) private var model
    @Namespace private var zoom
    @State private var path: [UUID] = []
    /// The landing's pushes (design 131, Review switch "Landing pages"): a thing's page, and the doors.
    @State private var thing: Route?
    @State private var door: NotesDoor?

    var body: some View {
        NavigationStack(path: $path) {
            front
                .navigationDestination(for: UUID.self) { id in
                    NoteEditor(noteID: id)
                        .navigationTransition(.zoom(sourceID: id, in: zoom))
                }
                .navigationDestination(item: $thing) { ObjectPage(route: $0) }
                .navigationDestination(item: $door) { door in
                    if door == .all {
                        NotesIndex(zoom: zoom) { path.append($0) }
                    } else {
                        NotesDoorPage(door: door, zoom: zoom) { path.append($0) }
                    }
                }
        }
        .environment(\.animateEntrance, true)
        #if DEBUG
            .task { NotesDemo.seedIfRequested(model) }
        #endif
    }
}

extension NotesView {
    /// The landing when "Landing pages" is on, else the list as it was.
    @ViewBuilder
    private var front: some View {
        if LandingSwitch.isOn {
            NotesLandingPage(zoom: zoom, openNote: { path.append($0) }, openThing: { thing = $0 },
                             openDoor: { door = $0 })
        } else {
            NotesIndex(zoom: zoom) { path.append($0) }
        }
    }
}

#if DEBUG
    /// `-demoNotes`: a few notes to look at, for previews and recordings.
    @MainActor
    enum NotesDemo {
        static func seedIfRequested(_ model: AppModel) {
            guard LaunchFlags.has("-demoNotes") else { return }
            if NoteList(store: model.store, classes: model.classes).recent().isEmpty {
                for body in [
                    "Sleep is training too\nEight hours this week and the bar moved faster.",
                    "@Bench Press felt heavy on the third set\nMaybe the grip. Try a touch narrower on Thursday.",
                    "Ideas for the garage gym\nRubber floor, a second bench, chalk that doesn't get everywhere.",
                ] {
                    _ = try? model.engine.perform(CreateNote(body: body), by: .user)
                }
            }
            // A list with something left, so the Log's switcher has a second word.
            let trip = "Weekend trip"
            if CreateList.existing(named: trip, in: model.store, classes: model.classes) == nil,
               let list = try? model.engine.perform(CreateList(name: trip), by: .user).output
            {
                for item in ["Book the train", "Charge the camera"] {
                    _ = try? model.engine.perform(AddListItem(list: list.id, text: item), by: .user)
                }
            }
            model.touch()
        }
    }
#endif

/// The list page: context line, hero, the writing line, then the notes.
private struct NotesIndex: View {
    let zoom: Namespace.ID
    let open: (UUID) -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draft = ""
    @State private var justWritten: UUID?
    /// A Claude key typed or pasted into the writing line: cleared at once, and Tess says where it goes (QA B1).
    @State private var refusedKey = false
    @FocusState private var writing: Bool

    var body: some View {
        let _ = model.revision
        let notes = NoteList(store: model.store, classes: model.classes).recent(limit: 200)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                SampleDataWord()
                // Read again as time passes, as in an open note.
                TimelineView(.periodic(from: .now, by: 30)) { _ in
                    Text(refusedKey ? claudeKeyLine
                        : NotesCopy.context(count: notes.count, latest: notes.first?.updatedAt, now: AppClock.now))
                }
                .font(Theme.voice)
                .foregroundStyle(refusedKey ? Theme.Colors.tess : Theme.Colors.context)
                .contentTransition(.opacity)
                .entrance(0)
                Text("Notes")
                    .textRole(.hero)
                    .wordFit("Notes")
                    .foregroundStyle(Theme.Colors.ink)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, Theme.Spacing.s)
                    .entrance(1, hero: true)

                WritingLine(text: $draft, focused: $writing, onSubmit: write)
                    .padding(.top, Theme.Spacing.xxl)
                    .entrance(2)
                    .onChange(of: draft) { _, new in
                        if looksLikeClaudeKey(new) {
                            draft = ""
                            withTesseraAnimation(Theme.Motion.house, reduceMotion: reduceMotion) { refusedKey = true }
                        } else if !new.isEmpty, refusedKey {
                            withTesseraAnimation(Theme.Motion.house, reduceMotion: reduceMotion) { refusedKey = false }
                        }
                    }

                if notes.isEmpty {
                    NotesEmpty()
                        .padding(.top, Theme.Spacing.section)
                        .entrance(3)
                } else {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(notes.enumerated()), id: \.element.id) { index, note in
                            NoteRow(note: note, now: AppClock.now, isNew: note.id == justWritten) { open(note.id) }
                                .matchedTransitionSource(id: note.id, in: zoom)
                                .entrance(3 + min(index, 2))
                                .transition(.asymmetric(insertion: .push(from: .top).combined(with: .opacity),
                                                        removal: .opacity))
                            NoteSeam()
                        }
                    }
                    .padding(.top, Theme.Spacing.xl)
                }
            }
            // Held to the leading edge, so a short page is never centred (Kaushik, Oct 21).
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Spacing.gutter)
            .padding(.top, Theme.Spacing.l)
            .padding(.bottom, Theme.Spacing.section)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .roomPage(.notes)
        .toolbarTitleDisplayMode(.inline)
    }

    private func write() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty,
              let note = try? model.engine.perform(CreateNote(body: text), by: .user).output else { return }
        withTesseraAnimation(Theme.Motion.house, reduceMotion: reduceMotion) {
            justWritten = note.id
            draft = ""
            model.touch()
        }
    }
}

/// The writing line: a cobalt dab, the text, and a hairline that inks in while you type.
private struct WritingLine: View {
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    let onSubmit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(alignment: .center, spacing: Theme.Spacing.m) {
                // Faint and filled at rest (a hollow ring read like a radio button), full cobalt while writing.
                PaintDab(color: Theme.Colors.tess, size: CGSize(width: 14, height: 12), seed: 3)
                    .opacity(focused.wrappedValue || !text.isEmpty ? 1 : 0.35)
                    .tesseraAnimation(Theme.Motion.house, value: focused.wrappedValue || !text.isEmpty)
                TextField("", text: $text, prompt: Text("Write something. @ links a thing")
                    .foregroundStyle(Theme.Colors.inkSecondary), axis: .vertical)
                    .textRole(.field)
                    .foregroundStyle(Theme.Colors.ink)
                    .focused(focused)
                    .submitLabel(.done)
                    .onSubmit(onSubmit)
                    // A vertical-axis field makes Return a newline and never submits (Kaushik, install 1): a typed
                    // newline is Return here.
                    .onChange(of: text) { _, new in
                        guard new.contains("\n") else { return }
                        text = new.replacing("\n", with: " ").trimmingCharacters(in: .whitespaces)
                        onSubmit()
                    }
                    .lineLimit(1 ... 4)
                    .accessibilityLabel("New note")
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Rectangle().fill(Theme.Colors.hairline)
                    Rectangle().fill(Theme.Colors.tess)
                        .frame(width: focused.wrappedValue || !text.isEmpty ? proxy.size.width : 0)
                }
            }
            .frame(height: Theme.Stroke.hairline)
            .tesseraAnimation(Theme.Motion.house, value: focused.wrappedValue || !text.isEmpty)
        }
    }
}

/// One note in two lines: its first line (mentions in cobalt) and one line of the rest, with when hanging right.
/// Links show in the editor only; the cobalt mention already says what the note is about.
struct NoteRow: View {
    let note: ObjectRecord
    let now: Date
    let isNew: Bool
    let open: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The first line, @ mentions in cobalt; with Together's link colours on, each mention in ink under a 1 pt line in
    /// its home app's accent instead (135 §3).
    private var titleLine: AttributedString {
        var line = NotesCopy.inked(note.title)
        // A private note keeps its plain cobalt: no app's colour says what it is about (QA on #1237).
        if Together.isOn(Together.linkColours),
           !NotesLanding(store: model.store, classes: model.classes).isPrivate(note)
        {
            LinkColours.underline(&line, text: note.title,
                                  homes: LinkColours.homes(of: note, store: model.store, classes: model.classes))
        }
        return line
    }

    var body: some View {
        let body = model.store.value("body", of: note)?.stringValue ?? ""
        let rest = NotesCopy.preview(of: body, isPrivate: model.store.value("isPrivate", of: note) == .bool(true))
        Button(action: open) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.l) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(titleLine)
                        .textRole(.bodyStrong)
                        .foregroundStyle(Theme.Colors.ink)
                        .lineLimit(1)
                        .multilineTextAlignment(.leading)
                    if !rest.isEmpty {
                        Text(rest)
                            .font(Theme.voice(size: 18))
                            .foregroundStyle(Theme.Colors.inkSecondary)
                            .lineLimit(1)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: Theme.Spacing.s)
                Text(NotesCopy.when(note.updatedAt, now: now))
                    .textRole(.data)
                    // Arrives in cobalt, then dries to inkSecondary (no-dots B8).
                    .foregroundStyle(isNew ? Theme.Colors.tess : Theme.Colors.inkSecondary)
                    .tesseraAnimation(Theme.Motion.dry(reduceMotion: reduceMotion) ?? .default, value: isNew)
                    .fixedSize()
            }
            .padding(.vertical, Theme.Spacing.l)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(HandleButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the note")
    }
}

/// A 1 px hairline between notes (lighter than the theme's row separator, which reads as a list here).
private struct NoteSeam: View {
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Rectangle()
            .fill(Theme.Colors.hairline)
            .frame(height: 1 / displayScale)
            .accessibilityHidden(true)
    }
}

private struct NotesEmpty: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("Nothing written yet")
                .textRole(.title)
                .wordFit("Nothing written yet")
                .foregroundStyle(Theme.Colors.ink)
            Text("Write above, or tell Tess \u{201C}note: bar felt heavy\u{201D}. @ links a note to a thing")
                .font(Theme.voice)
                .foregroundStyle(Theme.Colors.inkSecondary)
        }
    }
}

/// Copy for notes, kept in one place.
enum NotesCopy {
    static func context(count: Int, latest: Date?, now: Date) -> String {
        guard count > 0, let latest else { return "A place for loose thoughts" }
        let notes = count == 1 ? "One note" : "\(count) notes"
        return "\(notes), the latest \(when(latest, now: now, spoken: true))"
    }

    /// "now", "12 min", "3 h", "yesterday", "Tue", "14 Oct". Spoken form: "just now", "12 minutes ago"…
    static func when(_ date: Date, now: Date, spoken: Bool = false) -> String {
        let seconds = now.timeIntervalSince(date)
        let calendar = Calendar.current
        if seconds < 60 {
            return spoken ? "just now" : "now"
        }
        if seconds < 3600 {
            return spoken ? ago(Int(seconds / 60), "minute") : "\(Int(seconds / 60)) min"
        }
        // His day (04:00 to 04:00): a note from 23:30 is "2 h" at 01:30, not "yesterday".
        let tesseraDay = TesseraDay(calendar: calendar)
        if tesseraDay.isSameDay(date, now) {
            return spoken ? ago(Int(seconds / 3600), "hour") : "\(Int(seconds / 3600)) h"
        }
        if tesseraDay.day(of: date) == tesseraDay.day(-1, after: now) {
            return "yesterday"
        }
        if seconds < 6 * 86400 {
            return date.formatted(.dateTime.weekday(.abbreviated))
        }
        return date.formatted(.dateTime.day().month(.abbreviated))
    }

    private static func ago(_ count: Int, _ unit: String) -> String {
        "\(count) \(unit)\(count == 1 ? "" : "s") ago"
    }

    /// @ mentions in cobalt, the rest in the surrounding ink.
    static func inked(_ text: String) -> AttributedString {
        var attributed = AttributedString(text)
        for match in text.matches(of: /@\[[^\]]+\]|@[^\s@]+(?: [A-Z][^\s@]*)*/) {
            guard let lower = AttributedString.Index(match.range.lowerBound, within: attributed),
                  let upper = AttributedString.Index(match.range.upperBound, within: attributed) else { continue }
            attributed[lower ..< upper].foregroundColor = Theme.Colors.tess
        }
        return attributed
    }

    /// The row's second line. A private note shows only "Private note": no preview, nothing for VoiceOver to read.
    static func preview(of body: String, isPrivate: Bool) -> String {
        isPrivate ? "" : rest(of: body)
    }

    /// Everything after the first line, joined into one line.
    static func rest(of body: String) -> String {
        body.split(separator: "\n").dropFirst().map(String.init).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    @MainActor
    static func linkLine(_ links: [ObjectRecord], store: ObjectStore) -> String {
        links.map { $0.isClassObject ? ($0.classDef?.name ?? $0.title) : store.displayTitle(of: $0) }
            .joined(separator: " · ")
    }
}
