import Contacts
import ContactsUI
import FamilyControls
import SwiftUI
import UIKit

// MARK: - The gate

/// Drawn over everything when the automation runs, the notification is tapped, or Open is tapped
/// here. One breath that starts the moment the screen is up, then who and why, then the AI check.
struct GateView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    enum Phase { case open, shut, breath, form, checking, emergency }

    @State private var phase: Phase = .breath
    @State private var started = false
    @State private var breathKey = 0
    @State private var scale: CGFloat = Self.small
    @State private var word = "Breathe in"
    @State private var person: WAPerson?
    @State private var someoneElse = false
    @State private var reason = ""
    @State private var error: String?
    @State private var countdown = WAGate.emergencyWait
    @FocusState private var typing: Bool

    private static let small: CGFloat = 0.3
    private static let ring: CGFloat = 300

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            switch phase {
            case .open: openView
            case .shut: shutView
            case .breath: breathView
            case .form, .checking: formView
            case .emergency: emergencyView
            }
        }
        .preferredColorScheme(.dark)
        // The breath starts when the screen is really up, not while the app is still coming forward.
        .onAppear { if scenePhase == .active || model.demo != nil { start() } }
        .onChange(of: scenePhase) { _, now in
            guard now == .active else { return }
            if !started { start() } else if phase == .breath { breathKey += 1 }
        }
    }

    private func start() {
        started = true
        if model.demo == nil { model.refresh() }
        let g = model.wa
        if g.people.isEmpty { someoneElse = true }
        if g.isOpen() {
            phase = .open
        } else if g.shut() != nil {
            phase = .shut
        } else {
            phase = .breath
            breathKey += 1
        }
        demo()
    }

    /// CI screenshots: freeze each step at a moment worth looking at.
    private func demo() {
        switch model.demo {
        case "breath":
            breathKey = 0
            scale = 0.72
        case "form":
            phase = .form
            person = model.wa.people.first
            reason = "Reply to Sem about the edit he sent"
        case "emergency":
            countdown = 42
            phase = .emergency
        default: break
        }
    }

    // MARK: Breath

    private var breathView: some View {
        VStack(spacing: 0) {
            Spacer()
            ZStack {
                Circle()
                    .fill(Theme.ember.opacity(0.09))
                    .frame(width: Self.ring * scale, height: Self.ring * scale)
                Circle()
                    .stroke(Theme.ember, lineWidth: 1.5)
                    .frame(width: Self.ring * scale, height: Self.ring * scale)
                Text(word)
                    .font(.system(size: 22, weight: .light))
                    .foregroundStyle(Theme.text)
                    .contentTransition(.opacity)
            }
            .frame(width: Self.ring + 20, height: Self.ring + 20)
            Spacer()
            Button("Not now") { model.hideGate() }
                .buttonStyle(LinkStyle())
                .padding(.bottom, 24)
        }
        .task(id: breathKey) {
            guard breathKey > 0, model.demo == nil else { return }
            await breathe()
        }
    }

    /// 4 s in, 1.5 s hold, 6 s out. The first frame already moves.
    private func breathe() async {
        word = "Breathe in"
        withAnimation(.easeInOut(duration: 4)) { scale = 1 }
        do {
            try await Task.sleep(for: .seconds(4))
            withAnimation(.easeInOut(duration: 0.3)) { word = "Hold" }
            try await Task.sleep(for: .seconds(1.5))
            withAnimation(.easeInOut(duration: 0.3)) { word = "Breathe out" }
            withAnimation(.easeInOut(duration: 6)) { scale = Self.small }
            try await Task.sleep(for: .seconds(6))
        } catch {
            return
        }
        guard phase == .breath else { return }
        withAnimation(.easeInOut(duration: 0.3)) { phase = .form }
        try? await Task.sleep(for: .milliseconds(350))
        typing = true
    }

    // MARK: Who and why

    private var wordCount: Int { WAGate.words(reason).count }
    private var picked: Bool { person != nil || someoneElse }
    private var ready: Bool { picked && WAGate.isRealSentence(reason) && phase == .form }

    private var formView: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Eyebrow("WhatsApp")
                Spacer()
                Text("\(model.wa.opensLeft()) of \(model.wa.maxOpens) left")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.faint)
            }
            .padding(.top, 14)

            if !model.wa.people.isEmpty {
                label("Who").padding(.top, 34)
                FlowLayout(spacing: 8) {
                    ForEach(model.wa.people) { p in
                        pill(p.name, on: person == p) {
                            person = p
                            someoneElse = false
                        }
                    }
                    pill("Someone else", on: someoneElse) {
                        person = nil
                        someoneElse = true
                    }
                }
                .padding(.top, 12)
            }

            label("Why now").padding(.top, 30)
            TextField("Reply to Sem about the edit", text: $reason, axis: .vertical)
                .lineLimit(1...4)
                .focused($typing)
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(Theme.text)
                .padding(.vertical, 10)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(typing ? Theme.ember : Color.white.opacity(0.16))
                        .frame(height: 1)
                }
                .disabled(phase == .checking)
                .padding(.top, 6)
            HStack(alignment: .top, spacing: 12) {
                Text(error ?? "")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.warn)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Text("\(min(wordCount, 99))/\(WAGate.minWords)")
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                    .foregroundStyle(wordCount >= WAGate.minWords ? Theme.ok : Theme.faint)
            }
            .padding(.top, 10)

            Spacer(minLength: 24)

            Button {
                submit()
            } label: {
                if phase == .checking {
                    HStack(spacing: 10) {
                        ProgressView().tint(.black)
                        Text("Checking")
                    }
                } else {
                    Text(person.map { "Open chat with \($0.name)" } ?? "Open WhatsApp")
                }
            }
            .buttonStyle(EmberButtonStyle())
            .disabled(!ready)
            HStack {
                Button("Not now") { model.hideGate() }
                Spacer()
                emergencyLink
            }
            .buttonStyle(LinkStyle())
            .disabled(phase == .checking)
            .padding(.top, 14)
            .padding(.bottom, 8)
        }
        .padding(.horizontal, 24)
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Theme.faint)
    }

    private func pill(_ title: String, on: Bool, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(title)
                .font(.system(size: 15, weight: on ? .semibold : .regular))
                .foregroundStyle(on ? .black : Theme.text)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Capsule().fill(on ? Theme.ember : .clear))
                .overlay(Capsule().stroke(on ? Theme.ember : Color.white.opacity(0.18), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(phase == .checking)
    }

    private func submit() {
        guard ready else { return }
        typing = false
        error = nil
        withAnimation { phase = .checking }
        let who = person
        let text = reason
        Task {
            let refusal = await model.openWhatsApp(for: who, reason: text)
            if let refusal {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                withAnimation {
                    error = refusal
                    phase = model.wa.shut() == nil ? .form : .shut
                }
            } else {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
        }
    }

    // MARK: Shut, open, emergency

    private var shutView: some View {
        let g = model.wa
        let morning = g.beforeLock()
        return VStack(spacing: 0) {
            Spacer()
            Text(morning ? "Shut until \(WAGate.clock(g.lockUntilMin))" : "No opens left")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(Theme.text)
            Text(morning ? "Mornings are yours." : "WhatsApp opens again tomorrow.")
                .font(.system(size: 15))
                .foregroundStyle(Theme.dim)
                .padding(.top, 10)
            Spacer()
            Button("Close") { model.hideGate() }
                .buttonStyle(GhostButtonStyle())
            emergencyLink
                .buttonStyle(LinkStyle())
                .padding(.top, 16)
                .padding(.bottom, 24)
        }
        .padding(.horizontal, 24)
    }

    private var openView: some View {
        VStack(spacing: 0) {
            Spacer()
            Text("Open")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(Theme.text)
            Text(Fmt.left(model.wa.openUntil ?? Date()) + ", then it locks")
                .font(.system(size: 15))
                .foregroundStyle(Theme.dim)
                .padding(.top, 10)
            Spacer()
            Button("Back to WhatsApp") { model.reopenWhatsApp() }
                .buttonStyle(EmberButtonStyle())
            HStack {
                Button("Lock now") {
                    model.lockWhatsAppNow()
                    model.hideGate()
                }
                Spacer()
                Button("Close") { model.hideGate() }
            }
            .buttonStyle(LinkStyle())
            .padding(.top, 14)
            .padding(.bottom, 24)
        }
        .padding(.horizontal, 24)
    }

    @ViewBuilder private var emergencyLink: some View {
        if model.wa.emergenciesLeft() > 0 {
            Button("Emergency") {
                typing = false
                countdown = WAGate.emergencyWait
                withAnimation { phase = .emergency }
            }
        }
    }

    private var emergencyView: some View {
        VStack(spacing: 0) {
            Spacer()
            ZStack {
                Circle().stroke(Color.white.opacity(0.08), lineWidth: 1.5)
                Circle()
                    .trim(from: 0, to: CGFloat(countdown) / CGFloat(WAGate.emergencyWait))
                    .stroke(Theme.ember, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 1), value: countdown)
                Text("\(countdown)")
                    .font(.system(size: 56, weight: .light).monospacedDigit())
                    .foregroundStyle(Theme.text)
                    .contentTransition(.numericText())
            }
            .frame(width: 220, height: 220)
            Text("Emergency")
                .font(.system(size: 17))
                .foregroundStyle(Theme.text)
                .padding(.top, 32)
            Text("No reason. Opens for \(WAGate.emergencyMin) minutes. \(model.wa.emergenciesLeft()) left today.")
                .font(.system(size: 14))
                .foregroundStyle(Theme.faint)
                .multilineTextAlignment(.center)
                .padding(.top, 8)
            Spacer()
            Button("Cancel") {
                withAnimation { phase = model.wa.shut() == nil ? .form : .shut }
            }
            .buttonStyle(LinkStyle())
            .padding(.bottom, 24)
        }
        .padding(.horizontal, 24)
        .task(id: phase) {
            guard phase == .emergency, model.demo == nil else { return }
            while countdown > 0 {
                try? await Task.sleep(for: .seconds(1))
                // Leaving the screen or Cancel stops the clock.
                guard phase == .emergency, !Task.isCancelled else { return }
                withAnimation { countdown -= 1 }
            }
            model.emergencyOpen()
        }
    }
}

/// Plain text buttons: the gate has one real button per step.
struct LinkStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15))
            .foregroundStyle(Theme.dim)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.5 : (enabled ? 1 : 0.4))
    }
}

// MARK: - Today

/// WhatsApp on the Today tab: opens left, one button, today's log, and what still needs setting up.
struct WATodayCard: View {
    @EnvironmentObject private var model: AppModel
    @State private var guide = false

    var body: some View {
        Card {
            HStack {
                Eyebrow("WhatsApp")
                Spacer()
                if model.waHolding {
                    let free = model.waAway || model.wa.isOpen()
                    Text(model.waAway ? "Away, free" : model.wa.isOpen() ? "Open" : "Locked")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(free ? Theme.ok : Theme.faint)
                }
            }
            if !model.waPicked {
                Text("Lock WhatsApp behind one breath and a reason.")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.text)
                WAPickButton(title: "Pick WhatsApp")
            } else if !model.wa.on {
                Text("The gate is off. WhatsApp opens freely.")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.dim)
                Button("Switch it on") { model.updateWA { $0.on = true } }
                    .buttonStyle(GhostButtonStyle())
            } else if model.waAway {
                Text(model.waPlace == .school ? "At school. WhatsApp opens freely." : "Out. WhatsApp opens freely.")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text("The lock comes back at home and at the gym.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.dim)
                homeNotes
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(model.wa.opensLeft())")
                        .font(.system(size: 40, weight: .light, design: .rounded))
                        .foregroundStyle(Theme.ember)
                    Text("of \(model.wa.maxOpens) left today")
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.dim)
                    Spacer()
                    Button(model.wa.isOpen() ? "Back" : "Open") {
                        if model.wa.isOpen() { model.reopenWhatsApp() } else { model.showGate() }
                    }
                    .buttonStyle(GhostButtonStyle())
                }
                if model.wa.isOpen(), let until = model.wa.openUntil {
                    Text("Open, \(Fmt.left(until)).")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.ok)
                }
                if !model.notificationsOK {
                    note("bell.slash", "I need it on the lock screen reaches you through a notification.", "Allow") {
                        if model.notificationsDenied { model.openSettings() } else { model.askNotifications() }
                    }
                }
                if model.instantSeenAt == nil {
                    note("bolt", "Make the gate open the moment you tap WhatsApp.", "Set up") { guide = true }
                }
                homeNotes
                let today = model.wa.today()
                if !today.isEmpty {
                    Divider().overlay(Color.white.opacity(0.07))
                    ForEach(Array(today.suffix(4).reversed().enumerated()), id: \.offset) { _, e in
                        WAEntryRow(entry: e)
                    }
                }
            }
        }
        .sheet(isPresented: $guide) {
            InstantGateSheet()
                .presentationDetents([.large])
        }
    }

    /// Home only: what it still needs.
    @ViewBuilder private var homeNotes: some View {
        if model.waHome == nil {
            note("house", "Locked everywhere. Save your home and it locks only there and at the gym.", "Set") { model.tab = .rules }
        } else if !model.locationAlways {
            note("location", "Allow location Always so WhatsApp locks and unlocks as you move.", "Allow") {
                model.askAlwaysLocation()
            }
        }
    }

    private func note(_ icon: String, _ text: String, _ action: String, _ tap: @escaping () -> Void) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundStyle(Theme.ember)
                .frame(width: 18)
            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(Theme.dim)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(action, action: tap)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.ember)
        }
    }
}

/// The one-time Shortcuts automation that makes the gate instant. iOS lets no app make it for him.
struct InstantGateSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    private let steps = [
        "Open Shortcuts, tap Automation, then +.",
        "Tap App, choose WhatsApp, keep Is Opened ticked.",
        "Pick Run Immediately, switch Notify When Run off, tap Next.",
        "Tap New Blank Automation, then Add Action.",
        "Search Focus Belt, pick Open WhatsApp gate, tap Done.",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Make the gate instant")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Theme.text)
            Text("Then tapping WhatsApp opens the breath at once. No lock screen, no notification. Set it up once.")
                .font(.system(size: 15))
                .foregroundStyle(Theme.dim)
                .padding(.top, 8)
            VStack(alignment: .leading, spacing: 16) {
                ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Text("\(i + 1)")
                            .font(.system(size: 15, weight: .medium).monospacedDigit())
                            .foregroundStyle(Theme.ember)
                            .frame(width: 14)
                        Text(step)
                            .font(.system(size: 16))
                            .foregroundStyle(Theme.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.top, 28)
            Text("The first time it runs, iOS may ask to let Focus Belt open. Tap Allow.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.faint)
                .padding(.top, 24)
            Spacer(minLength: 20)
            Button("Open Shortcuts") {
                model.openShortcuts()
                dismiss()
            }
            .buttonStyle(EmberButtonStyle())
        }
        .padding(24)
        .padding(.top, 8)
        .background(Theme.bg.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }
}

struct WAEntryRow: View {
    let entry: WAEntry

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.who.isEmpty ? entry.reason : "\(entry.who): \(entry.reason)")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.text)
                    .lineLimit(2)
                Text(entry.at.formatted(date: .omitted, time: .shortened) + (entry.unchecked ? " · not checked, AI unreachable" : ""))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.faint)
            }
            Spacer(minLength: 0)
        }
    }

    private var icon: String {
        switch entry.kind {
        case "refused": return "xmark.circle.fill"
        case "emergency": return "exclamationmark.triangle.fill"
        default: return "checkmark.circle.fill"
        }
    }

    private var color: Color {
        switch entry.kind {
        case "refused": return Theme.warn
        case "emergency": return Theme.gold
        default: return Theme.ok
        }
    }
}

/// Opens the Screen Time picker for WhatsApp alone. Its own picker, so the Instagram pick and this
/// one never mix.
struct WAPickButton: View {
    @EnvironmentObject private var model: AppModel
    var title: String
    @State private var picking = false
    @State private var draft = FamilyActivitySelection()

    var body: some View {
        Button(title) {
            draft = model.waSelection
            picking = true
        }
        .buttonStyle(GhostButtonStyle())
        .disabled(!model.screenTimeOK)
        .familyActivityPicker(isPresented: $picking, selection: $draft)
        .onChange(of: picking) { _, open in
            if !open { model.setWASelection(draft) }
        }
    }
}

// MARK: - Rules

struct WARulesCard: View {
    @EnvironmentObject private var model: AppModel
    @State private var adding = false

    private let shutOptions: [(String, Int)] = [("No morning lock", 0), ("07:00", 420), ("08:00", 480), ("09:00", 540), ("10:00", 600)]

    var body: some View {
        Card {
            Eyebrow("WhatsApp gate")
            Toggle(isOn: Binding(get: { model.wa.on }, set: { v in model.updateWA { $0.on = v } })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Lock WhatsApp").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text)
                    Text(model.waPicked ? "Opens with a breath and a reason" : "Pick WhatsApp first")
                        .font(.system(size: 13)).foregroundStyle(Theme.dim)
                }
            }
            .disabled(!model.waPicked || !model.screenTimeOK)
            WAPickButton(title: model.waPicked ? "Change the WhatsApp pick" : "Pick WhatsApp")

            Divider().overlay(Color.white.opacity(0.08))
            Stepper(value: Binding(get: { model.wa.maxOpens }, set: { v in model.updateWA { $0.maxOpens = v } }), in: 1...10) {
                row("Opens a day", "\(model.wa.maxOpens)")
            }
            HStack {
                row("Shut until", model.wa.lockUntilMin == 0 ? "Off" : WAGate.clock(model.wa.lockUntilMin))
                Spacer()
                Menu {
                    ForEach(shutOptions, id: \.1) { opt in
                        Button(opt.0) { model.updateWA { $0.lockUntilMin = opt.1 } }
                    }
                } label: {
                    Text("Change").font(.system(size: 14, weight: .semibold))
                }
            }
            homeRows

            Divider().overlay(Color.white.opacity(0.08))
            Text("Each open lasts \(model.wa.allowMin) minutes. The emergency door (one minute wait, \(WAGate.emergencyMin) minutes open, \(WAGate.maxEmergencies) a day) always works.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.faint)

            Divider().overlay(Color.white.opacity(0.08))
            Text("People")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.text)
            Text("Pick one at the gate and WhatsApp opens straight into their chat, not the chat list.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.dim)
            ForEach(model.wa.people) { p in
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(p.name).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.text)
                        Text("+" + p.phone).font(.system(size: 12)).foregroundStyle(Theme.faint)
                    }
                    Spacer()
                    Button {
                        model.updateWA { $0.people.removeAll { $0.phone == p.phone } }
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.faint)
                    }
                    .accessibilityLabel("Remove \(p.name)")
                }
            }
            Button("Add a person") { adding = true }
                .buttonStyle(GhostButtonStyle())
        }
        .sheet(isPresented: $adding) {
            AddPersonSheet { person in
                model.updateWA { g in
                    g.people.removeAll { $0.phone == person.phone }
                    g.people.append(person)
                }
            }
            .presentationDetents([.medium])
        }
    }

    /// Where the lock runs.
    @ViewBuilder private var homeRows: some View {
        Divider().overlay(Color.white.opacity(0.08))
        HStack {
            row("Locked", model.waHome == nil ? "All but school" : "Home and gym")
            Spacer()
            if model.waHome != nil {
                Text(placeNow)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(model.waAway ? Theme.ok : Theme.faint)
            }
        }
        Text(model.waHome == nil
             ? "Save your home and WhatsApp locks only there and at the gym. At school it opens freely."
             : "At school and out WhatsApp opens freely. When the phone is not sure where you are, it stays locked.")
            .font(.system(size: 13))
            .foregroundStyle(Theme.dim)
            .fixedSize(horizontal: false, vertical: true)
        if let next = model.waNextHome {
            HStack {
                Text("New home counts from \(Fmt.until(next.from)).")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.faint)
                Spacer()
                Button("Cancel") { model.cancelHomeMove() }
                    .font(.system(size: 14, weight: .semibold))
            }
        } else {
            Button(model.findingHome ? "Finding you..." : model.waHome == nil ? "I'm home, save this place" : "Move home here") {
                model.saveHomeHere()
            }
            .buttonStyle(GhostButtonStyle())
            .disabled(model.findingHome)
            if model.waHome != nil {
                Text("A moved home counts after a day.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.faint)
            }
        }
        if model.waHome != nil && !model.locationAlways {
            Button("Allow location Always") { model.askAlwaysLocation() }
                .font(.system(size: 14, weight: .semibold))
        }
    }

    private var placeNow: String {
        switch model.waPlace {
        case .gym: return "At the gym"
        case .school: return "At school"
        default: return model.waAway ? "Out now" : "Home now"
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text)
            Text(value).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ember)
        }
    }
}

struct AddPersonSheet: View {
    let save: (WAPerson) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var number = ""

    private var phone: String { WAPerson.normPhone(number) }
    private var valid: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && phone.count >= 8 }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add a person")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(Theme.text)
            Button {
                ContactPick.shared.pick { n, num in
                    name = n
                    number = num
                }
            } label: {
                Label("Pick from contacts", systemImage: "person.crop.circle.badge.plus")
            }
            .buttonStyle(GhostButtonStyle())
            field("Name", text: $name, keyboard: .default)
            field("Number with country code, +420...", text: $number, keyboard: .phonePad)
            if !number.isEmpty {
                Text(phone.isEmpty ? "That is not a number." : "WhatsApp number: +" + phone)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.faint)
            }
            Spacer(minLength: 0)
            Button("Save") {
                save(WAPerson(name: name.trimmingCharacters(in: .whitespaces), phone: phone))
                dismiss()
            }
            .buttonStyle(EmberButtonStyle())
            .disabled(!valid)
        }
        .padding(22)
        .background(Theme.bg.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private func field(_ placeholder: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
        TextField(placeholder, text: text)
            .keyboardType(keyboard)
            .autocorrectionDisabled()
            .font(.system(size: 16))
            .padding(.horizontal, 14)
            .frame(minHeight: 46)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.06)))
    }
}

/// The system contact picker. It needs no Contacts permission: only the one picked number comes
/// back.
final class ContactPick: NSObject, CNContactPickerDelegate {
    static let shared = ContactPick()
    private var done: ((String, String) -> Void)?

    func pick(_ done: @escaping (String, String) -> Void) {
        self.done = done
        let picker = CNContactPickerViewController()
        picker.delegate = self
        picker.displayedPropertyKeys = [CNContactPhoneNumbersKey]
        picker.predicateForEnablingContact = NSPredicate(format: "phoneNumbers.@count > 0")
        // One number: picking the person is enough. Several: they pick the number.
        picker.predicateForSelectionOfContact = NSPredicate(format: "phoneNumbers.@count == 1")
        Self.top()?.present(picker, animated: true)
    }

    func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
        guard let number = contact.phoneNumbers.first?.value.stringValue else { return }
        done?(Self.name(contact), number)
        done = nil
    }

    func contactPicker(_ picker: CNContactPickerViewController, didSelect contactProperty: CNContactProperty) {
        guard let number = (contactProperty.value as? CNPhoneNumber)?.stringValue else { return }
        done?(Self.name(contactProperty.contact), number)
        done = nil
    }

    func contactPickerDidCancel(_ picker: CNContactPickerViewController) {
        done = nil
    }

    private static func name(_ c: CNContact) -> String {
        let full = [c.givenName, c.familyName].filter { !$0.isEmpty }.joined(separator: " ")
        return full.isEmpty ? c.organizationName : full
    }

    private static func top() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var vc = scene?.windows.first(where: \.isKeyWindow)?.rootViewController
        while let next = vc?.presentedViewController { vc = next }
        return vc
    }
}
