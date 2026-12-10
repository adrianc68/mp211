import SwiftUI

// Colores y controles que imitan la app Android (tarjetas blancas con borde gris, deslizadores con valor, radios en fila…)
enum Pal {
    static let bar = Color(red: 0.949, green: 0.949, blue: 0.949)        // F2F2F2
    static let panel = Color(red: 0.929, green: 0.929, blue: 0.929)      // EDEDED
    static let paperFrame = Color(red: 0.816, green: 0.816, blue: 0.816) // D0D0D0
    static let cardBorder = Color(red: 0.733, green: 0.733, blue: 0.733) // BBBBBB
}

struct SeekRow: View {
    let label: String
    let range: ClosedRange<Int>
    @Binding var value: Int
    var unit = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(label): \(value)\(unit)").font(.subheadline)
            Slider(value: Binding(get: { Double(value) }, set: { value = Int($0.rounded()) }),
                   in: Double(range.lowerBound)...Double(range.upperBound), step: 1)
        }
        .padding(.top, 6)
    }
}

struct ChoiceRow<T: Hashable>: View {
    let label: String
    let options: [(String, T)]
    @Binding var selection: T

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.subheadline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(options.indices, id: \.self) { i in
                        Button { selection = options[i].1 } label: {
                            HStack(spacing: 4) {
                                Image(systemName: selection == options[i].1 ? "largecircle.fill.circle" : "circle")
                                Text(options[i].0)
                            }
                        }.buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .padding(.top, 6)
    }
}

struct CheckRow: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: 6) {
                Image(systemName: isOn ? "checkmark.square.fill" : "square")
                Text(title).font(.subheadline)
                Spacer(minLength: 0)
            }
        }
        .buttonStyle(.plain)
        .padding(.vertical, 3)
    }
}

/// Botón de las tarjetas (como los Button de Android).
struct TonalButton: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) { Text(title).lineLimit(1).minimumScaleFactor(0.8) }
            .buttonStyle(.bordered)
            .tint(.accentColor)
    }
}

struct ToastView: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundColor(.white)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Color.black.opacity(0.85))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal, 24)
            .transition(.opacity)
    }
}
