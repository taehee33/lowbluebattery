import SwiftUI

/// 퍼센트를 직접 입력하는 칸. 입력하는 동안의 중간값은 적용하지 않고,
/// return을 누르거나 칸을 벗어날 때 범위 안으로 맞춰 확정한다.
public struct PercentField: View {
    let title: String
    let suffix: String
    let range: ClosedRange<Int>
    @Binding var value: Int
    @State private var draft: String
    @FocusState private var isFocused: Bool
    private static let step = 5

    public init(_ title: String, suffix: String, value: Binding<Int>, in range: ClosedRange<Int>) {
        self.title = title
        self.suffix = suffix
        self.range = range
        self._value = value
        self._draft = State(initialValue: String(value.wrappedValue))
    }

    public var body: some View {
        LabeledContent {
            HStack(spacing: 6) {
                TextField(title, text: $draft)
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(width: 52)
                    .focused($isFocused)
                    .onSubmit(commit)
                Text("% \(suffix)")
                Stepper(title) { nudge(Self.step) } onDecrement: { nudge(-Self.step) }
                    .labelsHidden()
            }
        } label: {
            Text(title)
            Text("\(range.lowerBound)~\(range.upperBound)% 사이로 입력").font(.caption)
        }
        .onChange(of: isFocused) { _, focused in if !focused { commit() } }
        .onChange(of: value) { _, new in draft = String(new) }
    }

    private func commit() {
        let new = Self.parse(draft, in: range) ?? value
        draft = String(new)
        if new != value { value = new }
    }

    private func nudge(_ delta: Int) {
        commit()
        value = min(range.upperBound, max(range.lowerBound, value + delta))
    }

    /// 숫자가 아니면 nil. 범위를 벗어난 값은 가장 가까운 끝값으로 맞춘다.
    static func parse(_ text: String, in range: ClosedRange<Int>) -> Int? {
        let cleaned = text.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)
        guard let number = Double(cleaned), number.isFinite else { return nil }
        return Int(min(Double(range.upperBound), max(Double(range.lowerBound), number.rounded())))
    }
}
