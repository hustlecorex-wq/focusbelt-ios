import FamilyControls
import SwiftUI

// MARK: - First run

struct SetupView: View {
    @EnvironmentObject private var model: AppModel
    let finish: () -> Void
    @State private var picking = false
    @State private var draft = FamilyActivitySelection()
    @State private var handle = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(spacing: 14) {
                    Orb(active: true, size: 150)
                    Text("Focus Belt")
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(Theme.text)
                    Text("Instagram without the feed, Reels, Explore or Search. Your DMs and your own profile stay.")
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.dim)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 16)

                Card {
                    StepRow(done: model.screenTimeOK, title: "1. Allow Screen Time",
                            detail: "This is how Focus Belt locks the Instagram app. Nothing leaves your phone.")
                    if !model.screenTimeOK {
                        Button("Allow") { model.askScreenTime() }.buttonStyle(GhostButtonStyle())
                    }
                }

                Card {
                    StepRow(done: model.hasPick, title: "2. Pick Instagram",
                            detail: "Search \"Instagram\" in the list and tick it. Add TikTok, or Chrome so Safari is the only way onto instagram.com, if you want those held too.")
                    Button(model.hasPick ? "Change apps" : "Choose apps") {
                        draft = model.selection
                        picking = true
                    }
                    .buttonStyle(GhostButtonStyle())
                    .disabled(!model.screenTimeOK)
                }

                Card {
                    StepRow(done: model.notificationsOK, title: "3. Allow notifications",
                            detail: "The Instagram lock screen has an \"Open my DMs\" button. It sends one notification that opens your DMs here.")
                    if !model.notificationsOK {
                        Button("Allow") { model.askNotifications() }.buttonStyle(GhostButtonStyle())
                    }
                }

                Card {
                    StepRow(done: model.handleSet, title: "4. Your Instagram username",
                            detail: "So your own profile, stories and reels stay open. Optional.")
                    HStack {
                        Text("@").foregroundStyle(Theme.faint)
                        TextField("username", text: $handle)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.done)
                            .onSubmit { model.update { $0.myHandle = handle } }
                    }
                    .font(.system(size: 17))
                    .padding(.horizontal, 14)
                    .frame(minHeight: 46)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.06)))
                }

                Card {
                    StepRow(done: model.safariOK, title: "5. Safari extension",
                            detail: "Optional. Same blocking on instagram.com in Safari, and YouTube Shorts open as normal videos.")
                    SafariSteps()
                }

                Button("Start holding") {
                    model.update { $0.myHandle = handle }
                    model.setLock(true)
                    finish()
                }
                .buttonStyle(EmberButtonStyle())
                .disabled(!(model.screenTimeOK && model.hasPick))

                if !(model.screenTimeOK && model.hasPick) {
                    Text("Steps 1 and 2 are needed. The rest can wait.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.faint)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear { handle = model.rules.myHandle }
        .familyActivityPicker(isPresented: $picking, selection: $draft)
        .onChange(of: picking) { _, open in
            if !open { model.setSelection(draft) }
        }
    }
}

struct SafariSteps: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array([
                "Open Settings, then Apps, then Safari",
                "Extensions, then Focus Belt: switch it on",
                "Set instagram.com and youtube.com to Allow",
            ].enumerated()), id: \.offset) { i, line in
                HStack(alignment: .top, spacing: 10) {
                    Text("\(i + 1)")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(.black)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Theme.ember.opacity(0.85)))
                    Text(line).font(.system(size: 14)).foregroundStyle(Theme.dim)
                }
            }
        }
    }
}

// MARK: - Today

struct TodayView: View {
    @EnvironmentObject private var model: AppModel
    @State private var strictSheet = false

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                hero
                WATodayCard()
                todayCard
                weekCard
                strictCard
                if model.lockOn && !model.screenTimeOK { brokenCard }
                if !model.safariOK { safariCard }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
        .refreshable { model.refresh() }
        .sheet(isPresented: $strictSheet) { StrictSheet().presentationDetents([.medium, .large]) }
    }

    private var hero: some View {
        VStack(spacing: 10) {
            Orb(active: model.holding, size: 200)
                .padding(.top, 8)
            Text(model.holding ? "Instagram is locked" : "Not holding")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Theme.text)
            Text(model.holding
                 ? "Feed, Reels, Explore and Search are gone. Your DMs are one tap away."
                 : (model.hasPick ? "The lock is off. Switch it on in Rules." : "Pick Instagram in Rules to start."))
                .font(.system(size: 15))
                .foregroundStyle(Theme.dim)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
            Button {
                model.tab = .dms
            } label: {
                Label("Open my DMs", systemImage: "paperplane.fill")
            }
            .buttonStyle(EmberButtonStyle())
            .padding(.top, 8)
        }
    }

    private var todayCard: some View {
        let today = model.stats.day(Date())
        let kinds = BlockKind.allCases.compactMap { k -> (BlockKind, Int)? in
            let n = today.counts[k.rawValue] ?? 0
            return n > 0 ? (k, n) : nil
        }
        return Card {
            Eyebrow("Today")
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(today.total)")
                    .font(.system(size: 52, weight: .bold, design: .rounded))
                    .foregroundStyle(LinearGradient(colors: [Theme.gold, Theme.ember], startPoint: .top, endPoint: .bottom))
                    .contentTransition(.numericText())
                Text(today.total == 1 ? "scroll stopped" : "scrolls stopped")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.dim)
            }
            if kinds.isEmpty {
                Text("Nothing yet today. Every blocked Reel, feed and Instagram open counts here.")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.faint)
            } else {
                FlowChips(items: kinds.map { "\($0.0.label) \($0.1)" })
            }
        }
    }

    private var weekCard: some View {
        let week = model.stats.week()
        let top = max(week.map(\.total).max() ?? 0, 1)
        return Card {
            HStack {
                Eyebrow("Last 7 days")
                Spacer()
                Text("\(model.stats.allTime) all time")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.faint)
            }
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(Array(week.enumerated()), id: \.offset) { i, d in
                    VStack(spacing: 6) {
                        Text(d.total > 0 ? "\(d.total)" : "")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.dim)
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(i == week.count - 1
                                  ? AnyShapeStyle(LinearGradient(colors: [Theme.gold, Theme.ember], startPoint: .top, endPoint: .bottom))
                                  : AnyShapeStyle(Theme.ember.opacity(0.35)))
                            .frame(height: max(6, CGFloat(d.total) / CGFloat(top) * 90))
                        Text(d.date.formatted(.dateTime.weekday(.narrow)))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(i == week.count - 1 ? Theme.text : Theme.faint)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 130, alignment: .bottom)
        }
    }

    private var strictCard: some View {
        Card(tint: model.strict.active() ? Theme.ember : nil) {
            HStack {
                Image(systemName: model.strict.active() ? "lock.fill" : "lock.open")
                    .foregroundStyle(model.strict.active() ? Theme.ember : Theme.dim)
                Eyebrow("Strict mode")
                Spacer()
            }
            if model.strict.active(), let until = model.strict.until {
                Text("On until \(Fmt.until(until))")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text("\(Fmt.left(until)). No unlocking, no looser rules, no deleting apps.")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.dim)
                Button("Add more time") { strictSheet = true }.buttonStyle(GhostButtonStyle())
            } else {
                Text("Lock the rules for a while so you cannot talk yourself out of them.")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.dim)
                Button("Start strict mode") { strictSheet = true }
                    .buttonStyle(GhostButtonStyle())
                    .disabled(!model.hasPick)
            }
        }
    }

    private var brokenCard: some View {
        Card(tint: Theme.warn) {
            Text("Screen Time access is off")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.text)
            Text("Instagram is not locked. Turn Focus Belt back on in Settings, Screen Time, or allow it again here.")
                .font(.system(size: 14))
                .foregroundStyle(Theme.dim)
            Button("Allow again") { model.askScreenTime() }.buttonStyle(GhostButtonStyle())
        }
    }

    private var safariCard: some View {
        Card {
            Eyebrow("Safari")
            Text("Hold instagram.com in Safari too")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.text)
            SafariSteps()
        }
    }
}

/// Chips that wrap onto new lines.
struct FlowChips: View {
    let items: [String]
    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(items, id: \.self) { item in
                Text(item)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Theme.ember.opacity(0.16)))
                    .overlay(Capsule().stroke(Theme.ember.opacity(0.35), lineWidth: 1))
            }
        }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width {
                y += row + spacing
                x = 0
                row = 0
            }
            x += s.width + spacing
            row = max(row, s.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + row)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX {
                y += row + spacing
                x = bounds.minX
                row = 0
            }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            row = max(row, s.height)
        }
    }
}

// MARK: - DMs

struct DMsView: View {
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "paperplane.fill").foregroundStyle(Theme.ember)
                Text("DMs")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Theme.text)
                Text("NO FEED · NO REELS")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1)
                    .foregroundStyle(Theme.ember)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Theme.ember.opacity(0.14)))
                Spacer()
                Button {
                    DMWeb.shared.goInbox()
                } label: {
                    Image(systemName: "tray.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                }
                .accessibilityLabel("Inbox")
                .foregroundStyle(Theme.text)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            WebViewHost()
        }
        .background(Theme.bg)
    }
}

// MARK: - Rules

struct RulesView: View {
    @EnvironmentObject private var model: AppModel
    @State private var picking = false
    @State private var draft = FamilyActivitySelection()
    @State private var handle = ""
    @State private var newAllowed = ""
    @State private var strictSheet = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Rules")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .padding(.top, 8)
                if model.strict.active(), let until = model.strict.until {
                    Card(tint: Theme.ember) {
                        Label("Strict until \(Fmt.until(until)). Rules can only get stricter.", systemImage: "lock.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.text)
                    }
                }
                UninstallLockCard()
                appsCard
                WARulesCard()
                webCard
                accountsCard
                Card {
                    Eyebrow("Strict mode")
                    Text("Locks every rule here, blocks unlocking Instagram and deleting apps until the time is up.")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.dim)
                    Button(model.strict.active() ? "Add more time" : "Start strict mode") { strictSheet = true }
                        .buttonStyle(GhostButtonStyle())
                        .disabled(!model.hasPick)
                }
                Card {
                    HStack {
                        Eyebrow("Safari extension")
                        Spacer()
                        Text(model.safariOK ? "Working" : "Not seen yet")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(model.safariOK ? Theme.ok : Theme.faint)
                    }
                    SafariSteps()
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear { handle = model.rules.myHandle }
        .familyActivityPicker(isPresented: $picking, selection: $draft)
        .onChange(of: picking) { _, open in
            if !open { model.setSelection(draft) }
        }
        .sheet(isPresented: $strictSheet) { StrictSheet().presentationDetents([.medium, .large]) }
    }

    private var appsCard: some View {
        Card {
            Eyebrow("Locked apps")
            Toggle(isOn: Binding(get: { model.lockOn }, set: { model.setLock($0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Lock Instagram").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text)
                    Text(model.hasPick ? "\(Locks.count(model.selection)) picked" : "Nothing picked yet")
                        .font(.system(size: 13)).foregroundStyle(Theme.dim)
                }
            }
            .disabled(!model.hasPick || !model.screenTimeOK)
            Button(model.hasPick ? "Change apps" : "Choose apps") {
                draft = model.selection
                picking = true
            }
            .buttonStyle(GhostButtonStyle())
            .disabled(!model.screenTimeOK)
            if !model.screenTimeOK {
                Button("Allow Screen Time") { model.askScreenTime() }.buttonStyle(GhostButtonStyle())
            }
        }
    }

    private var webCard: some View {
        Card {
            Eyebrow("Instagram in DMs and Safari")
            rule("Home feed", "Sends you to your DMs instead.", \.blockHome)
            rule("Reels tab", "The Reels button is dead.", \.blockReelsTab)
            rule("Reels from others", "Anyone not you or on your allowed list.", \.blockOtherReels)
            rule("Stories", "Everyone's but yours.", \.blockStories)
            rule("Explore", "The grid and everything hanging off it.", \.blockExplore)
            rule("Search", "Search in the DMs still finds people.", \.blockSearch)
            rule("YouTube Shorts", "Safari only. Shorts open as normal videos.", \.blockShorts)
            Divider().overlay(Color.white.opacity(0.08))
            Toggle(isOn: Binding(get: { model.rules.dmReelsOnce }, set: { v in model.update { $0.dmReelsOnce = v } })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Reels sent to me play once").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text)
                    Text("A reel a friend sends plays, but you cannot swipe on to the next.")
                        .font(.system(size: 13)).foregroundStyle(Theme.dim)
                }
            }
        }
    }

    private func rule(_ title: String, _ detail: String, _ key: WritableKeyPath<WebRules, Bool>) -> some View {
        Toggle(isOn: Binding(get: { model.rules[keyPath: key] }, set: { v in model.update { $0[keyPath: key] = v } })) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Block " + title.lowercased().replacingOccurrences(of: "youtube", with: "YouTube"))
                    .font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text)
                Text(detail).font(.system(size: 13)).foregroundStyle(Theme.dim)
            }
        }
    }

    private var accountsCard: some View {
        Card {
            Eyebrow("Accounts")
            Text("Your username keeps your own profile, stories and reels open. Allowed accounts' reels play too.")
                .font(.system(size: 14))
                .foregroundStyle(Theme.dim)
            field(prefix: "@", placeholder: "your username", text: $handle) {
                model.update { $0.myHandle = handle }
                handle = model.rules.myHandle
            }
            ForEach(model.rules.allowedHandles, id: \.self) { h in
                HStack {
                    Text("@" + h).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.text)
                    Spacer()
                    Button {
                        model.update { $0.allowedHandles.removeAll { $0 == h } }
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.faint)
                    }
                    .accessibilityLabel("Remove \(h)")
                }
            }
            field(prefix: "+", placeholder: "allow an account", text: $newAllowed) {
                let h = WebRules.normHandle(newAllowed)
                if !h.isEmpty { model.update { $0.allowedHandles.append(h) } }
                newAllowed = ""
            }
        }
    }

    private func field(prefix: String, placeholder: String, text: Binding<String>, submit: @escaping () -> Void) -> some View {
        HStack {
            Text(prefix).foregroundStyle(Theme.faint)
            TextField(placeholder, text: text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit(submit)
        }
        .font(.system(size: 16))
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.06)))
    }
}

// MARK: - Uninstall lock

struct UninstallLockCard: View {
    @EnvironmentObject private var model: AppModel
    @State private var asking = false
    @State private var steps = false

    var body: some View {
        Card(tint: model.uninstallLock ? Theme.ember : nil) {
            Eyebrow("Uninstall lock")
            if model.uninstallLock {
                Label(model.screenTimeOK ? "On for good. No app can be deleted." : "Screen Time access is off, so apps can be deleted.",
                      systemImage: model.screenTimeOK ? "lock.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.text)
                if !model.screenTimeOK {
                    Button("Allow again") { model.askScreenTime() }.buttonStyle(GhostButtonStyle())
                }
            } else {
                Text("Stops this iPhone deleting apps, Focus Belt included. There is no button to turn it off again.")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.dim)
                Button("Lock for good") { asking = true }
                    .buttonStyle(GhostButtonStyle())
                    .disabled(!model.screenTimeOK)
            }
            DisclosureGroup(isExpanded: $steps) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Without this you can still switch Focus Belt off in Settings and delete it.")
                    Text("1. Settings, Screen Time, Lock Screen Time Settings. Someone else types the passcode and keeps it. Skip the Apple Account recovery, or use theirs.")
                    Text("2. Same screen, Content & Privacy Restrictions: turn it on. Under iTunes & App Store Purchases set Deleting Apps to Don't Allow.")
                    Text("3. Check: turning Focus Belt off under Apps with Screen Time Access must ask for that passcode. Needs iOS 26.4 or later.")
                    Text("Erasing the iPhone still removes everything. No app can stop that.")
                }
                .font(.system(size: 14))
                .foregroundStyle(Theme.dim)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
            } label: {
                Text("Close the last way out").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
            }
            .tint(Theme.dim)
        }
        .alert("Lock uninstalling for good?", isPresented: $asking) {
            Button("Lock", role: .destructive) { model.lockUninstall() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("No app on this iPhone can be deleted while Focus Belt has Screen Time access. Updates still install.")
        }
    }
}

// MARK: - Strict mode

struct StrictSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var choice: (label: String, seconds: TimeInterval)?

    private let options: [(String, TimeInterval)] = [
        ("1 hour", 3600), ("1 day", 86400), ("1 week", 7 * 86400), ("30 days", 30 * 86400),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(model.strict.active() ? "Add strict time" : "Strict mode")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(Theme.text)
            Text("Until it ends: Instagram stays locked, rules can only get stricter, and no app can be deleted. iOS keeps one way out you should know about: switching Focus Belt off in Settings, Screen Time. Focus Belt cannot block that.")
                .font(.system(size: 14))
                .foregroundStyle(Theme.dim)
            ForEach(options, id: \.0) { opt in
                Button {
                    choice = (opt.0, opt.1)
                } label: {
                    HStack {
                        Text(opt.0).font(.system(size: 17, weight: .semibold))
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.faint)
                    }
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 52)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(0.07)))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(22)
        .background(Theme.bg.ignoresSafeArea())
        .alert("Strict for \(choice?.label.lowercased() ?? "")?",
               isPresented: Binding(get: { choice != nil }, set: { if !$0 { choice = nil } })) {
            Button("Start", role: .destructive) {
                if let c = choice { model.startStrict(for: c.seconds) }
                choice = nil
                dismiss()
            }
            Button("Cancel", role: .cancel) { choice = nil }
        } message: {
            Text("You cannot undo this until it ends.")
        }
    }
}
