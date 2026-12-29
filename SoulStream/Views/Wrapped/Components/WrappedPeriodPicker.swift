import SwiftUI

struct WrappedPeriodPicker: View {
    @Binding var selectedPeriod: WrappedPeriod
    let availablePeriods: [WrappedPeriod]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: SoulStreamSpacing.xs) {
                ForEach(availablePeriods, id: \.self) { period in
                    let isSelected = period == selectedPeriod
                    Button {
                        selectedPeriod = period
                    } label: {
                        Text(shortLabel(for: period))
                            .font(isSelected ? .soulStreamCellTitle : .soulStreamCaption)
                            .foregroundStyle(isSelected ? Color.soulStreamAccentText : .primary)
                            .padding(.horizontal, SoulStreamSpacing.m)
                            .padding(.vertical, SoulStreamSpacing.s)
                            .background(isSelected ? Color.soulStreamAccent : Color.primary.opacity(0.08))
                            .clipShape(Capsule())
                            .animation(.easeInOut(duration: 0.15), value: isSelected)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, SoulStreamSpacing.xs)
        }
        .contentMargins(.horizontal, SoulStreamSpacing.l, for: .scrollContent)
        .padding(.horizontal, -SoulStreamSpacing.l)
    }

    private func shortLabel(for period: WrappedPeriod) -> String {
        switch period {
        case .year(let year):
            return "\(year)"
        case .month(_, let month):
            return Calendar.current.shortMonthSymbols[month - 1]
        }
    }
}
