import ReadleDesign
import ReadleModel
import SwiftUI

extension ReadleAppModel {
    /// Changes fields of `settings` and saves them.
    func editSettings(_ change: (inout AppSettings) -> Void) {
        var updated = settings
        change(&updated)
        updateSettings(updated)
    }

    /// A binding to one field of `settings`; each change is saved at once.
    func setting<Value>(_ keyPath: WritableKeyPath<AppSettings, Value>) -> Binding<Value> {
        Binding(
            get: { @MainActor in self.settings[keyPath: keyPath] },
            set: { @MainActor value in self.editSettings { $0[keyPath: keyPath] = value } }
        )
    }

    /// A binding to the article type size, which is stored outside the database.
    var readingSize: Binding<Int> {
        Binding(
            get: { @MainActor in self.readingSizePoints },
            set: { @MainActor in self.readingSizePoints = $0 }
        )
    }
}

/// One setting: its name and an optional explanation on the left, its control on the right.
struct SettingRow<Label: View, Control: View>: View {
    private let label: Label
    private let control: Control

    init(_ title: String, detail: String? = nil, @ViewBuilder control: () -> Control) where Label == SettingLabel {
        label = SettingLabel(title, detail: detail)
        self.control = control()
    }

    init(@ViewBuilder label: () -> Label, @ViewBuilder control: () -> Control) {
        self.label = label()
        self.control = control()
    }

    var body: some View {
        HStack(alignment: .center, spacing: ReadleSpacing.l) {
            label.frame(maxWidth: .infinity, alignment: .leading)
            control
        }
        .padding(.vertical, 3)
    }
}

struct SettingLabel: View {
    private let title: String
    private let detail: String?

    init(_ title: String, detail: String? = nil) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).foregroundStyle(ReadleTheme.ink)
            if let detail {
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(ReadleTheme.muted)
                    .lineSpacing(3)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// A switch on the right of its name. The switch carries the name and the explanation for VoiceOver.
struct ToggleRow: View {
    private let title: String
    private let detail: String?
    @Binding private var isOn: Bool

    init(_ title: String, detail: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.detail = detail
        _isOn = isOn
    }

    var body: some View {
        SettingRow {
            SettingLabel(title, detail: detail).accessibilityHidden(true)
        } control: {
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .accessibilityHint(detail ?? "")
        }
    }
}

/// The prototype's `A− 21 pt A＋` control: two glass buttons around the current value.
struct ValueStepper: View {
    @Binding private var value: Int
    private let range: ClosedRange<Int>
    private let step: Int
    private let valueName: String
    private let valueText: (Int) -> String
    private let decreaseTitle: String
    private let increaseTitle: String
    private let decreaseLabel: String
    private let increaseLabel: String

    init(
        value: Binding<Int>,
        range: ClosedRange<Int>,
        step: Int = 1,
        valueName: String,
        valueText: @escaping (Int) -> String,
        decreaseTitle: String,
        increaseTitle: String,
        decreaseLabel: String,
        increaseLabel: String
    ) {
        _value = value
        self.range = range
        self.step = step
        self.valueName = valueName
        self.valueText = valueText
        self.decreaseTitle = decreaseTitle
        self.increaseTitle = increaseTitle
        self.decreaseLabel = decreaseLabel
        self.increaseLabel = increaseLabel
    }

    var body: some View {
        HStack(spacing: ReadleSpacing.s) {
            SecondaryPillButton(decreaseTitle) { value = max(range.lowerBound, value - step) }
                .disabled(value <= range.lowerBound)
                .accessibilityLabel(decreaseLabel)
            Text(valueText(value))
                .font(.callout.monospacedDigit())
                .foregroundStyle(ReadleTheme.ink)
                .frame(minWidth: 46)
                .accessibilityLabel(valueName)
                .accessibilityValue(valueText(value))
            SecondaryPillButton(increaseTitle) { value = min(range.upperBound, value + step) }
                .disabled(value >= range.upperBound)
                .accessibilityLabel(increaseLabel)
        }
    }
}
