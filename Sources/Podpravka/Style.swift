import SwiftUI

/// Liquid Glass on macOS 26, a blurred material with a soft shadow before that.
extension View {
    @ViewBuilder
    func glassPanel(_ shape: some Shape) -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
                .overlay(shape.stroke(Color.primary.opacity(0.08)))
                .shadow(color: .black.opacity(0.18), radius: 14, y: 5)
        }
    }

    @ViewBuilder
    func prominentButton() -> some View {
        if #available(macOS 26, *) { buttonStyle(.glassProminent) } else { buttonStyle(.borderedProminent) }
    }

    @ViewBuilder
    func softButton() -> some View {
        if #available(macOS 26, *) { buttonStyle(.glass) } else { buttonStyle(.bordered) }
    }
}

/// The transparency pattern shown behind see-through pixels.
struct Checkerboard: View {
    var cell: CGFloat = 5

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
            let columns = Int(ceil(size.width / cell)), rows = Int(ceil(size.height / cell))
            var path = Path()
            for row in 0..<rows {
                for column in 0..<columns where (row + column).isMultiple(of: 2) {
                    path.addRect(CGRect(x: CGFloat(column) * cell, y: CGFloat(row) * cell, width: cell, height: cell))
                }
            }
            context.fill(path, with: .color(Color(white: 0.86)))
        }
    }
}

/// A grid of preset colors plus the system color picker, for one color slot.
struct ColorChooser: View {
    @Binding var color: CGColor
    var columns = 8

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(22), spacing: 7), count: columns), spacing: 7) {
                ForEach(Editor.palette.indices, id: \.self) { index in
                    Swatch(color: Editor.palette[index], isSelected: Editor.palette[index] == color) {
                        color = Editor.palette[index]
                    }
                }
            }
            ColorPicker("Другой цвет…", selection: $color)
        }
    }
}

struct Swatch: View {
    let color: CGColor
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Circle()
            .fill(Color(cgColor: color))
            .overlay(Circle().strokeBorder(Color.primary.opacity(0.18)))
            .padding(isSelected ? 3 : 0)
            .overlay {
                if isSelected { Circle().strokeBorder(Color.accentColor, lineWidth: 2) }
            }
            .frame(width: 22, height: 22)
            .scaleEffect(isHovering ? 1.15 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: isHovering)
            .animation(.snappy, value: isSelected)
            .contentShape(Circle())
            .onHover { isHovering = $0 }
            .onTapGesture(perform: action)
    }
}
