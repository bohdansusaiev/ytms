import SwiftUI
import YTMKit

/// "Sort by [Recently saved ⌃⌄]": a library page's orders, YouTube Music's own, in a pop-up button.
struct LibrarySortPicker<Sort: Hashable>: View {
    let sorts: [Sort]
    let title: KeyPath<Sort, String>
    @Binding var selection: Sort?

    var body: some View {
        HStack(spacing: 10) {
            Text("Sort by")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)   // the picker's own label says it
            Picker("Sort by", selection: $selection) {
                ForEach(sorts, id: \.self) { sort in
                    Text(sort[keyPath: title]).tag(Optional(sort))
                }
            }
            .labelsHidden()
            .fixedSize()
        }
    }
}
