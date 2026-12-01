import SwiftUI

/// Premium: custom filter. Also drives job alerts.
struct FilterSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var keywords = ""
    @State private var excluded = ""
    @State private var types: Set<String> = []

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("e.g. swift, ios, remote", text: $keywords)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Include keywords")
                } footer: {
                    Text("Separate with commas. A job matches if it contains any of them.")
                }

                Section {
                    TextField("e.g. senior, unpaid", text: $excluded)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Exclude keywords")
                }

                Section("Job types") {
                    ForEach(JobTypes.all, id: \.self) { type in
                        Button {
                            if types.contains(type) { types.remove(type) } else { types.insert(type) }
                        } label: {
                            HStack {
                                Text(type).foregroundStyle(.white)
                                Spacer()
                                if types.contains(type) { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                            }
                        }
                    }
                }

                Section {
                    Button("Reset filter", role: .destructive) {
                        keywords = ""; excluded = ""; types = []
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Custom Filter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        app.filter = CustomFilter(keywords: parse(keywords), excluded: parse(excluded), types: Array(types))
                        dismiss()
                    }
                }
            }
            .onAppear {
                keywords = app.filter.keywords.joined(separator: ", ")
                excluded = app.filter.excluded.joined(separator: ", ")
                types = Set(app.filter.types)
            }
        }
        .preferredColorScheme(.dark)
    }

    private func parse(_ text: String) -> [String] {
        text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}
