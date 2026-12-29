import SwiftUI
import UniformTypeIdentifiers

// MARK: - Glisser-déposer dans la liste des profils

extension UTType {
    /// Déclaré dans Info.plist. Propre à Reso : aucune autre app ne le fournit ni ne l'accepte.
    static let profileListItem = UTType(exportedAs: "com.reso.profile-list-item")
}

/// Ce qui est en train d'être déplacé.
enum ListDrag: Equatable {
    case profiles(Set<UUID>)
    case group(String)

    /// Le contenu reste dans la vue : seul le type voyage, pour reconnaître un glissement de Reso.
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
    /// Dans le groupe visé.
    case inside
    /// Avant ou après la ligne visée.
    case edge(VerticalEdge)
}

struct DropMark: Equatable {
    let target: String
    let place: DropPlace
}

/// Zone de dépôt avec son repère : un trait entre deux lignes, un cadre autour d'un groupe.
struct DropZone: ViewModifier {
    let target: String
    @Binding var drag: ListDrag?
    @Binding var mark: DropMark?
    /// Selon la moitié survolée. Nil : dépôt refusé.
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
            // `onDrag` n'autorise que la copie : proposer un déplacement ferait refuser le dépôt par macOS.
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
