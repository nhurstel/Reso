import SwiftUI
import UniformTypeIdentifiers

// MARK: - Drag and drop in the profile list

extension UTType {
    /// Declared in Info.plist. Specific to Reso: no other app provides or accepts it.
    static let profileListItem = UTType(exportedAs: "com.reso.profile-list-item")
}

/// What is being moved.
enum ListDrag: Equatable {
    case profiles(Set<UUID>)
    case group(String)

    /// The content stays in the view: only the type travels, to recognize a drag from Reso.
    var provider: NSItemProvider {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(
            forTypeIdentifier: UTType.profileListItem.identifier, visibility: .ownProcess
        ) { completion in
            completion(Data(), nil)
            return nil
        }
        return provider
    }
}

enum DropPlace: Equatable {
    /// In the target group.
    case inside
    /// Before or after the target row.
    case edge(VerticalEdge)
}

struct DropMark: Equatable {
    let target: String
    let place: DropPlace
}

/// Drop zone with its marker: a line between two rows, a frame around a group.
struct DropZone: ViewModifier {
    let target: String
    @Binding var drag: ListDrag?
    @Binding var mark: DropMark?
    /// Depends on the hovered half. Nil: drop refused.
    let place: (ListDrag, VerticalEdge) -> DropPlace?
    let onDrop: (ListDrag, DropPlace) -> Void
    @State private var height: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .background {
                GeometryReader { geometry in
                    Color.clear
                        .onAppear { height = geometry.size.height }
                        .onChange(of: geometry.size.height) { height = $0 }
                }
            }
            .overlay { if let mark, mark.target == target { indicator(mark.place) } }
            .onDrop(of: [.profileListItem], delegate: Delegate(zone: self))
    }

    @ViewBuilder
    private func indicator(_ place: DropPlace) -> some View {
        switch place {
        case .inside:
            RoundedRectangle(cornerRadius: DashboardTheme.radius)
                .strokeBorder(DashboardTheme.ink, lineWidth: DashboardTheme.Stroke.focus)
                .padding(.horizontal, DashboardTheme.rowInset)
                .allowsHitTesting(false)
        case .edge(let edge):
            Rule(thickness: DashboardTheme.Stroke.focus)
                .padding(.horizontal, DashboardTheme.rowInset)
                .frame(maxHeight: .infinity, alignment: edge == .top ? .top : .bottom)
                .allowsHitTesting(false)
        }
    }

    private struct Delegate: DropDelegate {
        let zone: DropZone

        private func place(_ info: DropInfo) -> DropPlace? {
            zone.drag.flatMap { zone.place($0, info.location.y < zone.height / 2 ? .top : .bottom) }
        }

        func validateDrop(info: DropInfo) -> Bool {
            info.hasItemsConforming(to: [.profileListItem]) && place(info) != nil
        }

        func dropUpdated(info: DropInfo) -> DropProposal? {
            let place = place(info)
            zone.mark = place.map { DropMark(target: zone.target, place: $0) }
            // `onDrag` only allows copying: proposing a move would make macOS refuse the drop.
            return DropProposal(operation: place == nil ? .forbidden : .copy)
        }

        func dropExited(info: DropInfo) {
            if zone.mark?.target == zone.target { zone.mark = nil }
        }

        func performDrop(info: DropInfo) -> Bool {
            defer { zone.mark = nil; zone.drag = nil }
            guard let drag = zone.drag, let place = place(info) else { return false }
            zone.onDrop(drag, place)
            return true
        }
    }
}
