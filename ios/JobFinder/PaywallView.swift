import StoreKit
import SwiftUI

struct PaywallView: View {
    @EnvironmentObject private var store: StoreManager
    @Environment(\.dismiss) private var dismiss
    @State private var selectedID = Config.lifetimeProductID

    private var selected: Product? { store.products.first { $0.id == selectedID } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    Image(systemName: "crown.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(.yellow)
                        .padding(.top, 8)
                    Text("JobFinder Premium").font(.title.bold()).foregroundStyle(.white)

                    VStack(alignment: .leading, spacing: 16) {
                        feature("nosign", "No ads", "Browse without banners or interruptions.")
                        feature("bell.badge.fill", "First alerts", "Get notified when new jobs match your filters.")
                        feature("line.3.horizontal.decrease.circle.fill", "Custom filters", "Include and exclude keywords and job types.")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if store.products.isEmpty {
                        VStack(spacing: 10) {
                            ProgressView().tint(.white)
                            Button("Reload prices") { Task { await store.loadProducts() } }
                        }
                        .padding(.vertical, 20)
                    } else {
                        VStack(spacing: 12) {
                            ForEach(store.products) { product in planCard(product) }
                        }
                    }

                    Button {
                        guard let product = selected else { return }
                        Task { await store.purchase(product) }
                    } label: {
                        Group {
                            if store.isWorking { ProgressView().tint(.white) } else { Text("Continue").font(.headline) }
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(selected == nil ? Color.gray : Theme.accent, in: Capsule())
                    }
                    .disabled(selected == nil || store.isWorking)

                    Button("Restore Purchases") { Task { await store.restore() } }
                        .font(.subheadline)
                        .disabled(store.isWorking)

                    Text(disclosure)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .multilineTextAlignment(.center)

                    HStack(spacing: 20) {
                        Link("Terms of Use", destination: Config.termsURL)
                        Link("Privacy Policy", destination: Config.privacyURL)
                    }
                    .font(.caption)
                }
                .padding(20)
            }
            .background(Theme.bg.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
            .alert("JobFinder Premium", isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(store.message ?? "")
            }
            .onChange(of: store.isPremium) { premium in if premium { dismiss() } }
            .task { if store.products.isEmpty { await store.loadProducts() } }
        }
        .preferredColorScheme(.dark)
    }

    private var disclosure: String {
        let monthly = store.products.first { $0.id == Config.monthlyProductID }?.displayPrice ?? "the listed price"
        return "Monthly plan: \(monthly) per month, charged to your Apple ID and renewed automatically unless canceled at least 24 hours before the end of the period. Manage or cancel in Settings > Apple ID > Subscriptions. Lifetime is a one-time purchase."
    }

    private func feature(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).font(.title3).foregroundStyle(Theme.accent).frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(.white)
                Text(detail).font(.subheadline).foregroundStyle(Theme.secondaryText)
            }
        }
    }

    private func planCard(_ product: Product) -> some View {
        let isLifetime = product.id == Config.lifetimeProductID
        let isSelected = product.id == selectedID
        return Button { selectedID = product.id } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(isLifetime ? "Lifetime" : "Monthly").font(.headline).foregroundStyle(.white)
                        if isLifetime { TagChip(text: "Best value") }
                    }
                    Text(isLifetime ? "\(product.displayPrice) one-time payment" : "\(product.displayPrice) per month")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isSelected ? Theme.accent : Theme.secondaryText)
            }
            .padding(16)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(isSelected ? Theme.accent : Theme.stroke, lineWidth: isSelected ? 2 : 1))
        }
    }
}
