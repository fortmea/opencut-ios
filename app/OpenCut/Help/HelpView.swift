import SwiftUI

/// Help topics, reachable from the library. The same text is in the user guide on the project site.
struct HelpView: View {
    @Environment(\.dismiss) private var dismiss
    var showTour: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        dismiss()
                        showTour()
                    } label: {
                        Label("Ver o tour de novo", systemImage: "sparkles")
                    }
                    .accessibilityIdentifier("help-tour")
                }
                ForEach(HelpContent.topics) { topic in
                    NavigationLink {
                        ScrollView {
                            Text(LocalizedStringKey(topic.body))
                                .font(.body)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(20)
                        }
                        .navigationTitle(LocalizedStringKey(topic.title))
                        .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        Label(LocalizedStringKey(topic.title), systemImage: topic.symbol)
                    }
                    .accessibilityIdentifier("help-\(topic.id)")
                }
            }
            .navigationTitle("Ajuda")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: { dismiss() }) { Image(systemName: "xmark") }
                        .accessibilityIdentifier("help-close")
                }
            }
        }
    }
}

/// The first-launch tour.
struct TourView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                ForEach(Array(HelpContent.tour.enumerated()), id: \.element.id) { index, item in
                    VStack(spacing: 18) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 64))
                            .foregroundStyle(Theme.accent)
                        Text(LocalizedStringKey(item.title))
                            .font(.title2.weight(.bold))
                            .multilineTextAlignment(.center)
                        Text(LocalizedStringKey(item.body))
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(32)
                    .tag(index)
                }
            }
            .tabViewStyle(.page)
            .indexViewStyle(.page(backgroundDisplayMode: .always))
            HStack {
                Button("Pular") { dismiss() }
                    .accessibilityIdentifier("tour-skip")
                Spacer()
                Button {
                    if page < HelpContent.tour.count - 1 { withAnimation { page += 1 } } else { dismiss() }
                } label: {
                    Text(page < HelpContent.tour.count - 1 ? LocalizedStringKey("Próximo") : LocalizedStringKey("Começar"))
                        .fontWeight(.semibold)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Theme.accent))
                        .foregroundStyle(.white)
                }
                .accessibilityIdentifier("tour-next")
            }
            .padding(24)
        }
        .background(Theme.background.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tour")
    }
}

enum Tour {
    static let seenKey = "tourSeen"

    /// First launch only; UI tests ask for it explicitly with `-ShowTour`.
    static var shouldShowAtLaunch: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-ShowTour") { return true }
        #if DEBUG
        if UITestSeed.scenario != nil { return false }
        #endif
        return !UserDefaults.standard.bool(forKey: seenKey)
    }
}
