import SwiftUI

/// A slider that changes its setting once, when you let go. Writing the setting on every step of a drag saved it,
/// recompiled profiles and restarted live tests dozens of times a second, so every slider lagged. While dragging,
/// the slider and its number (`display`) follow your hand; a change made without a drag (keyboard, accessibility)
/// is saved straight away.
/// `preview`: for settings you only see (an overlay's size or opacity), the setting follows the drag so you see
/// it change; `preview(true)` is called when the drag starts and `preview(false)` when you let go, so the owner can
/// hold its saving until then.
public struct SettledSlider<Label: View>: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double?
    var display: ((Double) -> String)?
    var preview: ((Bool) -> Void)?
    let label: Label
    @State private var live: Double?
    @State private var editing = false

    public init(value: Binding<Double>, in range: ClosedRange<Double>, step: Double? = nil, display: ((Double) -> String)? = nil,
         preview: ((Bool) -> Void)? = nil, @ViewBuilder label: () -> Label) {
        _value = value; self.range = range; self.step = step; self.display = display; self.preview = preview; self.label = label()
    }

    public var body: some View {
        let shown = Binding<Double>(get: { live ?? value }, set: { v in
            if editing && preview == nil { live = v } else { value = v; live = nil }
        })
        HStack(spacing: 8) {
            Group {
                if let step { Slider(value: shown, in: range, step: step, label: { label }, onEditingChanged: changed) }
                else { Slider(value: shown, in: range, label: { label }, onEditingChanged: changed) }
            }
            if let display {
                Text(display(live ?? value)).font(.callout.monospacedDigit()).foregroundStyle(.secondary).frame(width: 64, alignment: .trailing)
            }
        }
    }

    private func changed(_ isEditing: Bool) {
        editing = isEditing
        if preview != nil { preview?(isEditing); return }
        if !isEditing, let l = live { live = nil; if l != value { value = l } }
    }
}

public extension SettledSlider where Label == EmptyView {
    public init(value: Binding<Double>, in range: ClosedRange<Double>, step: Double? = nil, display: ((Double) -> String)? = nil,
         preview: ((Bool) -> Void)? = nil) {
        self.init(value: value, in: range, step: step, display: display, preview: preview) { EmptyView() }
    }
}
