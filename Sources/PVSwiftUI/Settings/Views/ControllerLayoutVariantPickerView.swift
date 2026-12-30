//
//  ControllerLayoutVariantPickerView.swift
//  PVUI
//
//  SwiftUI picker for selecting a per-system controller layout variant
//  (e.g. Genesis 3-Button vs 6-Button, Wii Wiimote vs Classic Controller).
//

import SwiftUI
import PVCoreBridge
import PVUIBase
import SkinKitWidgets

/// An inline settings row that lets the user pick a controller layout variant
/// for a specific console (e.g. Genesis 3-Button vs 6-Button Pad).
struct ControllerLayoutVariantPicker: View {
    let variants: [ControllerLayoutVariant]
    let selectedVariantID: String
    let onSelect: (String) -> Void

    var body: some View {
        Text("Controller layout").font(.subheadline.bold()).consoleSectionLabel()
        ForEach(variants) { variant in
            let selected = variant.id == selectedVariantID
            Button { onSelect(variant.id) } label: {
                HStack(spacing: 12) {
                    Image(systemName: variant.sfSymbol).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(variant.displayName).font(.callout.weight(.medium))
                        if let description = variant.description {
                            Text(description).font(.footnote).opacity(0.8)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .consoleWidget(.choice)
                .contentShape(Rectangle())
            }
            .accessibilityAddTraits(selected ? .isSelected : [])
            .catalogButtonStyle()
        }
    }
}
