import SwiftUI

/// Horizontal Transmission Pieces Bar for the transfer list row.
struct MiniPiecesBarView: View {
    let completeness: [Float]
    let tintColor: Color

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            context.fill(Path(roundedRect: rect, cornerRadius: size.height / 2), with: .color(Color.primary.opacity(0.09)))

            guard !completeness.isEmpty else { return }
            let count = completeness.count
            let cellWidth = size.width / CGFloat(count)
            let clipPath = Path(roundedRect: rect, cornerRadius: size.height / 2)

            context.clip(to: clipPath)
            for idx in 0..<count {
                let val = CGFloat(max(0, min(1, completeness[idx])))
                guard val > 0.01 else { continue }
                let cellRect = CGRect(
                    x: CGFloat(idx) * cellWidth,
                    y: 0,
                    width: ceil(cellWidth),
                    height: size.height
                )
                context.fill(Path(cellRect), with: .color(tintColor.opacity(0.25 + 0.75 * val)))
            }
        }
    }
}

enum PiecesDisplayMode: String, CaseIterable, Identifiable {
    case progress = "Progress"
    case availability = "Availability"

    var id: String { rawValue }
}

/// Authentic Transmission 18x18 Pieces Map (matching macosx/PiecesView.mm),
/// including orange blink feedback when a piece transitions to complete.
struct PiecesMapView: View {
    let torrentID: Int
    let pieceCount: Int
    let completeness: [Float]
    let availability: [Int8]
    @Binding var mode: PiecesDisplayMode

    @State private var previousCompleteness: [Float] = []
    @State private var blinkingIndices: Set<Int> = []

    private let maxAcross = 18

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Pieces Map")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Picker("Pieces Mode", selection: $mode) {
                    ForEach(PiecesDisplayMode.allCases) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 210)
            }

            let cellCount = min(max(1, pieceCount), maxAcross * maxAcross)
            let across = max(1, Int(ceil(sqrt(Double(cellCount)))))
            let rows = max(1, Int(ceil(Double(cellCount) / Double(across))))

            Canvas { context, size in
                let gap: CGFloat = 2
                let cellW = (size.width - gap * CGFloat(across - 1)) / CGFloat(across)
                let cellH = (size.height - gap * CGFloat(rows - 1)) / CGFloat(rows)

                for i in 0..<cellCount {
                    let row = i / across
                    let col = i % across
                    let rect = CGRect(
                        x: CGFloat(col) * (cellW + gap),
                        y: CGFloat(row) * (cellH + gap),
                        width: max(2, cellW),
                        height: max(2, cellH)
                    )
                    let color = colorForCell(at: i)
                    context.fill(
                        Path(roundedRect: rect, cornerRadius: 3),
                        with: .color(color)
                    )
                }
            }
            .aspectRatio(CGFloat(across) / CGFloat(rows), contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: 340)
            .padding(10)
            .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .onChange(of: completeness) { _, newValue in
                detectBlinks(newValue)
            }

            legendView
        }
    }

    private func colorForCell(at index: Int) -> Color {
        if blinkingIndices.contains(index) {
            return TransmissionTheme.pieceBlinkOrange
        }

        switch mode {
        case .progress:
            guard index < completeness.count else { return Color.primary.opacity(0.08) }
            let val = Double(max(0, min(1, completeness[index])))
            if val >= 0.999 {
                return TransmissionTheme.downloadingBlue
            } else if val <= 0.001 {
                return Color.primary.opacity(0.08)
            } else {
                return TransmissionTheme.downloadingBlue.opacity(0.2 + 0.7 * val)
            }
        case .availability:
            guard index < availability.count else { return Color.primary.opacity(0.08) }
            let avail = availability[index]
            if avail == -1 {
                return TransmissionTheme.downloadingBlue
            } else if avail == 0 {
                return Color.primary.opacity(0.08)
            } else {
                let fraction = min(1.0, Double(avail) / 10.0)
                return TransmissionTheme.seedingGreen.opacity(0.25 + 0.75 * fraction)
            }
        }
    }

    private func detectBlinks(_ newValues: [Float]) {
        guard previousCompleteness.count == newValues.count else {
            previousCompleteness = newValues
            return
        }
        var newlyDone: Set<Int> = []
        for idx in newValues.indices {
            if previousCompleteness[idx] < 1.0 && newValues[idx] >= 1.0 {
                newlyDone.insert(idx)
            }
        }
        previousCompleteness = newValues
        guard !newlyDone.isEmpty else { return }
        blinkingIndices.formUnion(newlyDone)
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            blinkingIndices.subtract(newlyDone)
        }
    }

    private var legendView: some View {
        HStack(spacing: 14) {
            legendDot(color: TransmissionTheme.downloadingBlue, label: "Have")
            if mode == .availability {
                legendDot(color: TransmissionTheme.seedingGreen, label: "Available")
            } else {
                legendDot(color: TransmissionTheme.downloadingBlue.opacity(0.45), label: "Partial")
            }
            legendDot(color: Color.primary.opacity(0.12), label: "Missing")
            legendDot(color: TransmissionTheme.pieceBlinkOrange, label: "Just Finished")
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 9, height: 9)
            Text(label)
        }
    }
}
