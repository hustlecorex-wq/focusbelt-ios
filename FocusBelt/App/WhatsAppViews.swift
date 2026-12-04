import Contacts
import ContactsUI
import FamilyControls
import SwiftUI
import UIKit

// MARK: - The gate

/// Drawn over everything when "I need it" is tapped on the WhatsApp lock screen, or Open WhatsApp
/// here. A breath first, then who it is for and why, then the AI check. The emergency door sits
/// at the bottom of every step.
struct GateView: View {
    @EnvironmentObject private var model: AppModel

    enum Phase { case open, shut, breath, form, checking, emergency }

    @State private var phase: Phase = .breath
    @State private var circle: CGFloat = 0.18
    @State private var breathLabel = "Breathe in"
    @State private var person: WAPerson?
    @State private var someoneElse = false
    @State private var reason = ""
    @State private var error: String?
    @State private var countdown = WAGate.emergencyWait
    @FocusState private var typing: Bool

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
        .onAppear(perform: start)
    }

    private func start() {
        model.refresh()
        let g = model.wa
        if g.isOpen() {
            phase = .open
        } else if g.shut() != nil {
            phase = .shut
        } else {
            phase = .breath
            Task { await breathe() }
        }
    }

    // MARK: Breath

    private var breathView: some View {
        VStack(spacing: 0) {
            Spacer()
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [Theme.gold, Theme.ember, Theme.deep.opacity(0.6)],
                                         center: .center, startRadius: 4, endRadius: 360))
                    .frame(width: 720, height: 720)
                    .scaleEffect(circle)
                    .blur(radius: 6)
                Text(breathLabel)
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.4), radius: 8)
                    .contentTransition(.opacity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Spacer()
            Text("One breath before WhatsApp.")
                .font(.system(size: 15))
                .foregroundStyle(Theme.dim)
                .padding(.bottom, 40)
        }
    }

    private func breathe() async {
        withAnimation(.easeInOut(duration: 4)) { circle = 1.0 }
        try? await Task.sleep(nanoseconds: 4_000_000_000)
        withAnimation { breathLabel = "Hold" }
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        withAnimation { breathLabel = "Breathe out" }
        withAnimation(.easeInOut(duration: 6)) { circle = 0.18 }
        try? await Task.sleep(nanoseconds: 6_000_000_000)
        guard phase == .breath else { return }
        withAnimation(.easeInOut(duration: 0.35)) { phase = .form }
        try? await Task.sleep(nanoseconds: 400_000_000)
        typing = true
    }

    // MARK: Who and why

    private var wordCount: Int { WAGate.words(reason).count }
    private var picked: Bool { person != nil || someoneElse }
    private var ready: Bool { picked && WAGate.isRealSentence(reason) && phase == .form }

    private var formView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Who is it for?")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .padding(.top, 24)
                FlowLayout(spacing: 8) {
                    ForEach(model.wa.people) { p in
                        chip(p.name, on: person == p) {
                            person = p
                            someoneElse = false
                        }
                    }
                    chip("Someone else", on: someoneElse) {
                        person = nil
                        someoneElse = true
                    }
                }
                if model.wa.people.isEmpty {
                    Text("Add the people you message most in Rules, and the gate opens straight into their chat.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.faint)
                }

                Text("Why do you need it right now?")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .padding(.top, 6)
                TextField("Reply to Sem about the VSL he sent", text: $reason, axis: .vertical)
                    .lineLimit(3...6)
                    .focused($typing)
                    .font(.system(size: 17))
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(0.07)))
                    .disabled(phase == .checking)
                HStack {
                    Text("\(min(wordCount, 99)) of \(WAGate.minWords) words")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(wordCount >= WAGate.minWords ? Theme.ok : Theme.faint)
                    Spacer()
                    Text("\(model.wa.opensLeft()) of \(model.wa.maxOpens) opens left · \(model.wa.allowMin) min")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.faint)
                }
                if let error {
                    Label(error, systemImage: "hand.raised.fill")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Theme.warn)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Button {
                    submit()
                } label: {
                    if phase == .checking {
                        HStack(spacing: 10) {
                            ProgressView().tint(.black)
                            Text("Checking your reason")
                        }
                    } else {
                        Text(person.map { "Open chat with \($0.name)" } ?? "Open WhatsApp")
                    }
                }
                .buttonStyle(EmberButtonStyle())
                .disabled(!ready)
                .padding(.top, 4)

                Button("Not now") { model.gateShown = false }
                    .buttonStyle(GhostButtonStyle())
                    .frame(maxWidth: .infinity)
                    .disabled(phase == .checking)

                emergencyLink
                    .padding(.top, 18)
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 30)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func chip(_ title: String, on: Bool, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(on ? .black : Theme.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Capsule().fill(on ? AnyShapeStyle(Theme.ember) : AnyShapeStyle(Color.white.opacity(0.08))))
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
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "moon.zzz.fill")
                .font(.system(size: 54))
                .foregroundStyle(Theme.ember)
            Text("WhatsApp is shut")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Theme.text)
            Text(model.wa.shut() ?? "")
                .font(.system(size: 16))
                .foregroundStyle(Theme.dim)
                .multilineTextAlignment(.center)
            Spacer()
            Button("Close") { model.gateShown = false }
                .buttonStyle(EmberButtonStyle())
            emergencyLink
                .padding(.bottom, 20)
        }
        .padding(.horizontal, 24)
    }

    private var openView: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "lock.open.fill")
                .font(.system(size: 50))
                .foregroundStyle(Theme.ok)
            Text("WhatsApp is open")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Theme.text)
            Text(Fmt.left(model.wa.openUntil ?? Date()) + ". Then it locks by itself.")
                .font(.system(size: 16))
                .foregroundStyle(Theme.dim)
            Spacer()
            Button("Back to WhatsApp") { model.reopenWhatsApp() }
                .buttonStyle(EmberButtonStyle())
            Button("Lock it now") {
                model.lockWhatsAppNow()
                model.gateShown = false
            }
            .buttonStyle(GhostButtonStyle())
            Button("Close") { model.gateShown = false }
                .buttonStyle(GhostButtonStyle())
                .padding(.bottom, 20)
        }
        .padding(.horizontal, 24)
    }

    @ViewBuilder private var emergencyLink: some View {
        let left = model.wa.emergenciesLeft()
        if left > 0 {
            Button {
                typing = false
                countdown = WAGate.emergencyWait
                withAnimation { phase = .emergency }
            } label: {
                Text("Emergency? Open it without a reason (\(left) left today)")
                    .font(.system(size: 13, weight: .medium))
                    .underline()
                    .foregroundStyle(Theme.faint)
            }
            .frame(maxWidth: .infinity)
            .disabled(phase == .checking)
        } else {
            Text("No emergency opens left today. If it is urgent, they can call you.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.faint)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
    }

    private var emergencyView: some View {
        VStack(spacing: 20) {
            Spacer()
            Text("Emergency door")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(Theme.text)
            Text("No AI, no reason. Wait one minute and WhatsApp opens for \(WAGate.emergencyMin) minutes. It is logged.")
                .font(.system(size: 15))
                .foregroundStyle(Theme.dim)
                .multilineTextAlignment(.center)
            ZStack {
                Circle().stroke(Color.white.opacity(0.08), lineWidth: 10)
                Circle()
                    .trim(from: 0, to: CGFloat(countdown) / CGFloat(WAGate.emergencyWait))
                    .stroke(Theme.ember, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 1), value: countdown)
                Text("\(countdown)")
                    .font(.system(size: 54, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.text)
                    .contentTransition(.numericText())
            }
            .frame(width: 190, height: 190)
            .padding(.vertical, 10)
            Spacer()
            Button("Cancel") {
                withAnimation { phase = model.wa.shut() == nil ? .form : .shut }
            }
            .buttonStyle(GhostButtonStyle())
            .padding(.bottom, 24)
        }
        .padding(.horizontal, 24)
        .task(id: phase) {
            guard phase == .emergency else { return }
            while countdown > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                // Leaving the screen or Cancel stops the clock.
                guard phase == .emergency, !Task.isCancelled else { return }
                withAnimation { countdown -= 1 }
            }
            model.emergencyOpen()
        }
    }
}

// MARK: - Today

/// WhatsApp on the Today tab: locked or open, opens left, and today's reasons.
struct WATodayCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Card(tint: model.waHolding ? nil : Theme.ember) {
            HStack {
                Image(systemName: "message.fill").foregroundStyle(Theme.ember)
                Eyebrow("WhatsApp")
                Spacer()
                if model.waHolding {
                    Text(model.wa.isOpen() ? "Open" : "Locked")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(model.wa.isOpen() ? Theme.ok : Theme.ember)
                }
            }
            if !model.waPicked {
                Text("Lock WhatsApp behind a breath and a reason")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text("It opens for \(model.wa.allowMin) minutes when you say who it is for and why. \(model.wa.maxOpens) opens a day, shut before \(WAGate.clock(model.wa.lockUntilMin)).")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.dim)
                WAPickButton(title: "Pick WhatsApp")
            } else if !model.wa.on {
                Text("The gate is off. WhatsApp opens freely.")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.dim)
                Button("Switch the gate on") { model.updateWA { $0.on = true } }
                    .buttonStyle(GhostButtonStyle())
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(model.wa.opensLeft())")
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .foregroundStyle(LinearGradient(colors: [Theme.gold, Theme.ember], startPoint: .top, endPoint: .bottom))
                    Text("of \(model.wa.maxOpens) opens left today")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Theme.dim)
                }
                if model.wa.isOpen(), let until = model.wa.openUntil {
                    Text("Open: \(Fmt.left(until)).")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.ok)
                }
                Button(model.wa.isOpen() ? "Back to WhatsApp" : "Open WhatsApp") {
                    if model.wa.isOpen() { model.reopenWhatsApp() } else { model.gateShown = true }
                }
                .buttonStyle(GhostButtonStyle())
                let today = model.wa.today()
                if !today.isEmpty {
                    Divider().overlay(Color.white.opacity(0.08))
                    ForEach(Array(today.suffix(6).reversed().enumerated()), id: \.offset) { _, e in
                        WAEntryRow(entry: e)
                    }
                }
            }
        }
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
