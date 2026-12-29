import AppKit
import SwiftUI

// MARK: - Surface

extension View {
    /// Police, encre et fond de la charte. À poser à la racine de chaque fenêtre et de chaque feuille.
    func appSurface() -> some View {
        self
            .font(DashboardTheme.bodyFont)
            .lineSpacing(DashboardTheme.lineSpacing)
            .foregroundStyle(DashboardTheme.ink)
            .tint(DashboardTheme.ink)
            .background(DashboardTheme.background.ignoresSafeArea())
    }

    /// Fond d'un bloc. Les composants placés dessus prennent l'encre correspondante.
    func onSupport(_ support: Support, radius: CGFloat = DashboardTheme.radius) -> some View {
        self
            .foregroundStyle(support.ink)
            .background { RoundedRectangle(cornerRadius: radius).fill(support.fill) }
            .environment(\.support, support)
    }

    /// Légende, note ou donnée périmée.
    func caption() -> some View {
        self
            .font(DashboardTheme.captionFont)
            .foregroundStyle(DashboardTheme.secondary)
    }
}

// MARK: - Filet

/// Filet de séparation, adouci. À partir de 2 px, il porte une information et prend la couleur de l'encre.
struct Rule: View {
    var thickness: CGFloat = DashboardTheme.Stroke.normal
    var axis: Axis = .horizontal

    var body: some View {
        Rectangle()
            .fill(thickness > DashboardTheme.Stroke.normal ? DashboardTheme.ink : DashboardTheme.separation)
            .frame(width: axis == .vertical ? thickness : nil, height: axis == .horizontal ? thickness : nil)
            .accessibilityHidden(true)
    }
}

// MARK: - Graduations

/// Traits de 1 px tous les 6 px, épaissis à 4 px jusqu'à la valeur atteinte.
struct Graduations: View {
    /// Nombre de traits épaissis.
    let filled: Int
    @Environment(\.support) private var support

    static let step: CGFloat = 6
    static let height: CGFloat = 14

    var body: some View {
        Canvas { context, size in
            let count = Int((size.width + 2) / Self.step)
            for index in 0..<max(count, 0) {
                let isFilled = index < filled
                let bar = CGRect(
                    x: CGFloat(index) * Self.step, y: 0,
                    width: isFilled ? DashboardTheme.Stroke.filled : DashboardTheme.Stroke.normal,
                    height: size.height)
                context.fill(Path(bar), with: .color(isFilled ? support.ink : support.frame))
            }
        }
        .frame(height: Self.height)
        .accessibilityHidden(true)
    }
}

/// Avancement d'une action. Toujours accompagné d'un texte.
struct ProgressLine: View {
    let label: String
    let value: Double

    var body: some View {
        GeometryReader { geometry in
            let count = (geometry.size.width + 2) / Graduations.step
            Graduations(filled: Int((count * min(max(value, 0), 1)).rounded(.down)))
        }
        .frame(height: Graduations.height)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(value.formatted(.percent.precision(.fractionLength(0))))
    }
}

// MARK: - Action en cours

private struct BusyKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var isBusy: Bool {
        get { self[BusyKey.self] }
        set { self[BusyKey.self] = newValue }
    }
}

/// Bouton d'une action qui dure. Pendant l'action, cinq graduations remplacent le texte,
/// la largeur ne change pas et un second appui est sans effet, à la souris comme au clavier.
struct ActionButton: View {
    let title: String
    let isBusy: Bool
    let action: () -> Void

    init(_ title: String, isBusy: Bool, action: @escaping () -> Void) {
        self.title = title
        self.isBusy = isBusy
        self.action = action
    }

    var body: some View {
        Button(title, action: press)
            .environment(\.isBusy, isBusy)
            .accessibilityValue(isBusy ? "Action en cours" : "")
    }

    func press() {
        guard !isBusy else { return }
        action()
    }
}

struct BusyGraduations: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Un passage dure 600 ms, en six pas. Fixe si le système réduit les animations.
    static let interval = 0.1

    var body: some View {
        Group {
            if reduceMotion {
                Graduations(filled: 3)
            } else {
                TimelineView(.periodic(from: .now, by: Self.interval)) { context in
                    Graduations(filled: Int(context.date.timeIntervalSinceReferenceDate / Self.interval) % 6)
                }
            }
        }
        .frame(width: 28)
    }
}

// MARK: - Boutons

/// Cadre de 1 px, rempli au survol. `isProminent` : bouton principal, cadre de 2 px et texte en gras,
/// un seul par écran. `isCompact` : action placée dans une ligne ou un en-tête.
struct FramedButtonStyle: ButtonStyle {
    var isProminent = false
    var isCompact = false

    func makeBody(configuration: Configuration) -> some View {
        FramedButton(configuration: configuration, isProminent: isProminent, isCompact: isCompact)
    }

    private struct FramedButton: View {
        let configuration: Configuration
        let isProminent: Bool
        let isCompact: Bool
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.isBusy) private var isBusy
        @Environment(\.support) private var support
        @State private var isHovered = false

        private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: DashboardTheme.radius) }

        var body: some View {
            let isFilled = isEnabled && !isBusy && (isHovered || configuration.isPressed)
            configuration.label
                .font(isCompact ? DashboardTheme.captionFont : DashboardTheme.bodyFont)
                .fontWeight(isProminent ? .bold : .regular)
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(isFilled ? support.fill : support.ink)
                .opacity(isBusy ? 0 : 1)
                .overlay { if isBusy { BusyGraduations() } }
                .padding(.horizontal, isCompact ? 8 : 14)
                .padding(.vertical, isCompact ? 2 : 6)
                .background { shape.fill(isFilled ? support.ink : .clear) }
                .overlay {
                    shape.strokeBorder(
                        isFilled || isProminent ? support.ink : support.frame,
                        lineWidth: isProminent ? DashboardTheme.Stroke.focus : DashboardTheme.Stroke.normal)
                }
                .opacity(isEnabled ? 1 : DashboardTheme.disabledOpacity)
                .contentShape(Rectangle())
                .onHover { isHovered = $0 }
        }
    }
}

/// Lien vers un autre écran : souligné de 1 px, 2 px au survol.
struct TextLinkButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        LinkButton(configuration: configuration)
    }

    private struct LinkButton: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.support) private var support
        @State private var isHovered = false

        var body: some View {
            let isStrong = (isHovered || configuration.isPressed) && isEnabled
            configuration.label
                .lineLimit(1)
                .fixedSize()
                .padding(.bottom, 3)
                .overlay(alignment: .bottom) {
                    // Le haut du trait est fixe : le survol l'épaissit vers le bas.
                    Rectangle()
                        .fill(support.ink)
                        .frame(height: isStrong ? DashboardTheme.Stroke.focus : DashboardTheme.Stroke.normal)
                        .frame(height: DashboardTheme.Stroke.focus, alignment: .top)
                }
                .opacity(isEnabled ? 1 : DashboardTheme.disabledOpacity)
                .contentShape(Rectangle())
                .onHover { isHovered = $0 }
        }
    }
}

extension ButtonStyle where Self == FramedButtonStyle {
    static var framed: FramedButtonStyle { FramedButtonStyle() }
    static var prominent: FramedButtonStyle { FramedButtonStyle(isProminent: true) }
    static var compact: FramedButtonStyle { FramedButtonStyle(isCompact: true) }
}

extension ButtonStyle where Self == TextLinkButtonStyle {
    static var textLink: TextLinkButtonStyle { TextLinkButtonStyle() }
}

// MARK: - Barre d'icônes

struct IconAction: Identifiable {
    let title: String
    /// Symbole SF.
    let symbol: String
    let shortcut: String
    var isDisabled = false
    let action: () -> Void

    var id: String { title }
}

/// Le nom de l'action survolée s'affiche aussitôt à côté : l'infobulle de macOS met plus d'une seconde.
struct IconToolbar: View {
    let actions: [IconAction]
    @State private var hovered: String?
    @FocusState private var focused: String?

    private var described: IconAction? {
        actions.first { $0.id == hovered } ?? actions.first { $0.id == focused }
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(actions) { item in
                Button(action: item.action) {
                    Image(systemName: item.symbol)
                        .font(.system(size: 15))
                        .frame(width: 20, height: 22)
                }
                .buttonStyle(FramedButtonStyle(isCompact: true))
                .focused($focused, equals: item.id)
                .disabled(item.isDisabled)
                .onHover { isInside in
                    if isInside { hovered = item.id } else if hovered == item.id { hovered = nil }
                }
                .accessibilityLabel(item.title)
            }
            if let described {
                VStack(alignment: .leading, spacing: 0) {
                    Text(described.title)
                    Text(described.shortcut).foregroundStyle(DashboardTheme.secondary)
                }
                .font(DashboardTheme.captionFont)
                .fixedSize()
                .padding(.leading, 3)
                .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
        }
        // Hauteur fixe : le texte au survol ne déplace pas la liste.
        .frame(height: 32)
    }
}

// MARK: - Onglets

/// L'onglet actif est en gras et souligné de 3 px. Un filet adouci signale le survol des autres.
struct TabLinks<Value: Hashable>: View {
    let label: String
    let options: [Value]
    @Binding var selection: Value
    let title: (Value) -> String

    var body: some View {
        HStack(spacing: DashboardTheme.linkSpacing) {
            ForEach(options, id: \.self) { option in
                TabLink(title: title(option), isSelected: option == selection) { selection = option }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

private struct TabLink: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            // Le texte gras masqué réserve la largeur : les onglets ne bougent pas.
            ZStack(alignment: .leading) {
                Text(title).bold().hidden()
                Text(title).bold(isSelected)
            }
            .lineLimit(1)
            .fixedSize()
            .padding(.vertical, 5)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(isSelected ? DashboardTheme.ink : DashboardTheme.separation)
                    .frame(height: DashboardTheme.Stroke.strong)
                    .opacity(isSelected || isHovered ? 1 : 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Champs

/// Libellé au-dessus, erreur ou précision en dessous.
struct Field<Content: View>: View {
    let label: String
    var error: String?
    var hint: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
            content
            if let error {
                ErrorText(error)
            } else if let hint {
                Text(hint)
                    .caption()
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Erreur placée sous un champ ou un résultat.
struct ErrorText: View {
    let message: String

    init(_ message: String) { self.message = message }

    var body: some View {
        StatusLabel(.critical, message)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
    }
}

/// Ligne sous le texte : 1 px, 2 px au survol, 4 px pendant la saisie, 3 px critiques en erreur.
struct FieldLine: ViewModifier {
    let isFocused: Bool
    var hasError = false
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    private var thickness: CGFloat {
        if isFocused { return DashboardTheme.Stroke.filled }
        if hasError { return DashboardTheme.Stroke.strong }
        return isHovered && isEnabled ? DashboardTheme.Stroke.focus : DashboardTheme.Stroke.normal
    }

    func body(content: Content) -> some View {
        content
            .padding(.top, 4)
            .padding(.bottom, 7)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(hasError ? DashboardTheme.critical : DashboardTheme.ink)
                    .frame(height: thickness)
            }
            .opacity(isEnabled ? 1 : DashboardTheme.disabledOpacity)
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
            .alignmentGuide(.fieldLine) { $0[.bottom] }
    }
}

/// Aligne un bouton sur la ligne des champs voisins, même si une erreur s'affiche en dessous.
extension VerticalAlignment {
    private enum FieldLineAlignment: AlignmentID {
        static func defaultValue(in context: ViewDimensions) -> CGFloat { context[.bottom] }
    }

    static let fieldLine = VerticalAlignment(FieldLineAlignment.self)
}

struct TextInput: View {
    let label: String
    @Binding var text: String
    var example = ""
    var error: String?
    var hint: String?
    /// Adresse, port ou autre donnée technique : police à chasse fixe.
    var isData = false
    var autofocus = false
    var onSubmit: () -> Void = {}
    @FocusState private var isFocused: Bool

    var body: some View {
        Field(label: label, error: error, hint: hint) {
            TextField(label, text: $text, prompt: Text(example).foregroundColor(DashboardTheme.secondary))
                .labelsHidden()
                .textFieldStyle(.plain)
                .font(isData ? DashboardTheme.dataFont : DashboardTheme.bodyFont)
                .focused($isFocused)
                .onSubmit(onSubmit)
                .modifier(FieldLine(isFocused: isFocused, hasError: error != nil))
                .accessibilityHint(error ?? hint ?? "")
        }
        .onAppear { if autofocus { isFocused = true } }
    }
}

/// Nombre saisi au clavier ou réglé avec les flèches.
struct NumberInput: View {
    let label: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step = 1
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
            TextField(label, text: $text)
                .labelsHidden()
                .textFieldStyle(.plain)
                .font(DashboardTheme.dataFont)
                .multilineTextAlignment(.trailing)
                .focused($isFocused)
                .modifier(FieldLine(isFocused: isFocused))
                .frame(width: 48)
                .onSubmit(commit)
            Stepper(label, value: $value, in: range, step: step).labelsHidden()
        }
        .onAppear { text = String(value) }
        .onDisappear(perform: commit)
        .onChange(of: value) { text = String($0) }
        // Enregistré en fin de saisie : « 150 » passe par « 1 » puis « 15 ».
        .onChange(of: isFocused) { if !$0 { commit() } }
    }

    private func commit() {
        value = Self.value(from: text, in: range) ?? value
        text = String(value)
    }

    /// Ramené aux limites. Nil si le texte n'est pas un nombre entier.
    static func value(from text: String, in range: ClosedRange<Int>) -> Int? {
        guard let number = Int(text.trimmingCharacters(in: .whitespaces)) else { return nil }
        return min(max(number, range.lowerBound), range.upperBound)
    }
}

struct SearchField: View {
    let label: String
    /// Données parcourues par la recherche.
    let hint: String
    @Binding var text: String
    @FocusState private var isFocused: Bool

    var body: some View {
        Field(label: label) {
            HStack(spacing: 6) {
                TextField(label, text: $text, prompt: Text(hint).foregroundColor(DashboardTheme.secondary))
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .focused($isFocused)
                    .onExitCommand { text = "" }
                if !text.isEmpty {
                    Button("Effacer la recherche") { text = "" }.buttonStyle(.compact)
                }
            }
            .modifier(FieldLine(isFocused: isFocused))
        }
    }
}

/// Menu déroulant natif, présenté comme un champ : libellé, valeur sur une ligne et chevron.
struct SelectMenu<Value: Hashable>: View {
    let label: String
    let options: [Value]
    @Binding var selection: Value
    let title: (Value) -> String

    var body: some View {
        Field(label: label) {
            Menu {
                Picker(label, selection: $selection) {
                    ForEach(options, id: \.self) { Text(title($0)).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                Text("\(title(selection))  ▾")
            }
            .menuStyle(.button)
            .buttonStyle(SelectButtonStyle())
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(label)
            .accessibilityValue(title(selection))
        }
    }
}

private struct SelectButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .lineLimit(1)
            .fixedSize()
            .modifier(FieldLine(isFocused: configuration.isPressed))
    }
}

// MARK: - Choix

/// Carré ou cercle de 1 px, 2 px au survol, plein une fois retenu.
private struct ChoiceMark: View {
    let isOn: Bool
    let isRound: Bool
    let isHovered: Bool

    private static let size: CGFloat = 14

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: isRound ? Self.size / 2 : 3)
        shape
            .strokeBorder(
                DashboardTheme.ink,
                lineWidth: isHovered ? DashboardTheme.Stroke.focus : DashboardTheme.Stroke.normal)
            .overlay {
                if isOn {
                    RoundedRectangle(cornerRadius: isRound ? Self.size / 2 : 1)
                        .fill(DashboardTheme.ink)
                        .padding(3)
                }
            }
            .frame(width: Self.size, height: Self.size)
            .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
    }
}

struct CheckboxStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Checkbox(configuration: configuration)
            .accessibilityRepresentation {
                Toggle(isOn: configuration.$isOn) { configuration.label }
            }
    }

    private struct Checkbox: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovered = false

        var body: some View {
            Button {
                configuration.isOn.toggle()
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    ChoiceMark(isOn: configuration.isOn, isRound: false, isHovered: isHovered && isEnabled)
                    configuration.label
                        .multilineTextAlignment(.leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(isEnabled ? 1 : DashboardTheme.disabledOpacity)
            .onHover { isHovered = $0 }
        }
    }
}

extension ToggleStyle where Self == CheckboxStyle {
    static var square: CheckboxStyle { CheckboxStyle() }
}

/// Choix exclusif entre deux ou trois valeurs.
struct RadioGroup<Value: Hashable>: View {
    let label: String
    let options: [Value]
    @Binding var selection: Value
    let title: (Value) -> String
    @State private var hovered: Value?

    var body: some View {
        HStack(spacing: DashboardTheme.linkSpacing) {
            ForEach(options, id: \.self) { option in
                Button {
                    selection = option
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        ChoiceMark(isOn: option == selection, isRound: true, isHovered: option == hovered)
                        Text(title(option))
                    }
                    .fixedSize()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovered = $0 ? option : nil }
            }
        }
        .accessibilityRepresentation {
            Picker(label, selection: $selection) {
                ForEach(options, id: \.self) { Text(title($0)).tag($0) }
            }
        }
    }
}

// MARK: - Titres

struct PageHeader<Actions: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder let actions: Actions

    init(_ title: String, detail: String? = nil, @ViewBuilder actions: () -> Actions = { EmptyView() }) {
        self.title = title
        self.detail = detail
        self.actions = actions()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .font(DashboardTheme.titleFont)
                .accessibilityAddTraits(.isHeader)
            if let detail {
                Text(detail).lineLimit(1)
            }
            Spacer(minLength: 8)
            actions
        }
        .padding(.horizontal, DashboardTheme.margin)
        .padding(.top, 14)
        .padding(.bottom, 12)
    }
}

struct SectionTitle: View {
    let title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .bold()
            .accessibilityAddTraits(.isHeader)
    }
}

/// Liste vide : un constat, puis l'action possible.
struct EmptyState: View {
    let message: String
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: DashboardTheme.titleSpacing) {
            Text(message).bold()
            if let detail {
                Text(detail).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: DashboardTheme.textWidth, alignment: .leading)
        .padding(DashboardTheme.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Bandeau

/// Message en haut de l'écran. Fond rouge : état critique. Fond neutre plein : connexion perdue.
struct NoticeBar<Actions: View>: View {
    /// Nil : information sans état, donc sans symbole.
    let level: StatusLevel?
    let title: String
    var message: String?
    @ViewBuilder let actions: Actions

    private var support: Support {
        switch level {
        case .critical: return .critical
        case .lost:     return .lost
        default:        return .card
        }
    }

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                if let level { StatusLabel(level, title).bold() } else { Text(title).bold() }
                if let message { Text(message).bold(support.isFilled) }
            }
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            actions
        }
        .padding(.horizontal, DashboardTheme.margin - DashboardTheme.rowInset)
        .padding(.vertical, 10)
        .onSupport(support)
        .padding(.horizontal, DashboardTheme.rowInset)
        .padding(.top, DashboardTheme.rowInset)
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Données

struct MonoText: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(DashboardTheme.dataFont)
            .textSelection(.enabled)
    }
}

/// Intitulé et valeur. La copie est proposée au survol, au clavier, dans le menu contextuel
/// et dans les actions de VoiceOver. Avec `onEdit`, la valeur est soulignée comme un champ
/// et s'ouvre à la modification.
struct DataRow: View {
    let label: String
    let value: String
    var isData = true
    var isCopyable = true
    var onEdit: (() -> Void)?
    @State private var isHovered = false
    @FocusState private var isCopyFocused: Bool
    @Environment(\.support) private var support

    init(
        _ label: String, _ value: String, isData: Bool = true, isCopyable: Bool = true, onEdit: (() -> Void)? = nil
    ) {
        self.label = label
        self.value = value
        self.isData = isData
        self.isCopyable = isCopyable
        self.onEdit = onEdit
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .foregroundStyle(DashboardTheme.secondary)
                .frame(width: 140, alignment: .leading)
            if let onEdit {
                Button(action: onEdit) {
                    Text(value)
                        .font(DashboardTheme.dataFont)
                        .modifier(FieldLine(isFocused: false))
                }
                .buttonStyle(.plain)
                .help("Modifier : \(label.lowercased())")
            } else {
                Text(value)
                    .font(isData ? DashboardTheme.dataFont : DashboardTheme.bodyFont)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 26)
        // Posé sur la ligne : invisible, le bouton ne réduit pas la place de la valeur.
        .overlay(alignment: .trailing) {
            if isCopyable {
                Button("Copier la valeur") { value.copyToPasteboard() }
                    .buttonStyle(.compact)
                    .background(support.fill)
                    .focused($isCopyFocused)
                    .opacity(isHovered || isCopyFocused ? 1 : 0)
            }
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .contextMenu {
            if let onEdit { Button("Modifier la valeur", action: onEdit) }
            if isCopyable { Button("Copier la valeur") { value.copyToPasteboard() } }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value)
        .accessibilityAddTraits(onEdit == nil ? [] : .isButton)
        .accessibilityAction { onEdit?() }
        .accessibilityAction(named: "Copier la valeur") { if isCopyable { value.copyToPasteboard() } }
    }
}

/// Carte de valeurs, une par sujet, sous un intertitre.
struct DataSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title)
            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .onSupport(.card, radius: DashboardTheme.blockRadius)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Sections d'une liste

/// Intitulé d'une section, avec son nombre d'éléments.
struct ListSectionTitle: View {
    let title: String
    let count: Int

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title).bold()
            Text("\(count)")
        }
        .caption()
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(count)")
        .accessibilityAddTraits(.isHeader)
    }
}

/// Flèche d'un contenu repliable.
struct DisclosureMark: View {
    let isExpanded: Bool

    var body: some View {
        Text(isExpanded ? "▾" : "▸")
            .frame(width: 12, alignment: .leading)
            .accessibilityHidden(true)
    }
}

/// Toute la ligne déplie le contenu. Le style de macOS ne réagit que sur la flèche.
struct RowDisclosureStyle: DisclosureGroupStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                configuration.isExpanded.toggle()
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    DisclosureMark(isExpanded: configuration.isExpanded)
                    configuration.label
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(configuration.isExpanded ? "Déplié" : "Replié")
            if configuration.isExpanded { configuration.content }
        }
    }
}

extension DisclosureGroupStyle where Self == RowDisclosureStyle {
    static var row: RowDisclosureStyle { RowDisclosureStyle() }
}

/// Groupe de réglages sous un intertitre.
struct FormSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                SectionTitle(title)
                Rule()
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Tableaux

/// Largeur et alignement d'une colonne, communs à l'en-tête et aux lignes.
struct Column {
    /// Nil : la colonne occupe la place restante.
    var width: CGFloat?
    var alignment: Alignment = .leading
}

extension View {
    @ViewBuilder
    func column(_ column: Column) -> some View {
        if let width = column.width {
            lineLimit(1).frame(width: width, alignment: column.alignment)
        } else {
            lineLimit(1).frame(maxWidth: .infinity, alignment: column.alignment)
        }
    }
}

/// En-tête de tableau, souligné de 3 px.
struct TableHeader<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) { content }
                .bold()
                .padding(.horizontal, DashboardTheme.margin)
                .padding(.vertical, 6)
            Rule(thickness: DashboardTheme.Stroke.strong)
        }
    }
}

/// Titre de colonne qui trie le tableau. Une flèche indique le sens du tri actif.
struct SortHeader: View {
    let title: String
    let isActive: Bool
    var isAscending = true
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(isActive ? "\(title) \(isAscending ? "↑" : "↓")" : title)
                .underline(isHovered)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel("Trier par \(title.lowercased())")
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

/// Ligne de tableau ou de liste, séparée par un filet adouci. Sélection : surface teintée,
/// barre de 5 px et gras. État critique : ligne entière sur fond rouge.
struct RowStyle: ViewModifier {
    var isSelected = false
    var isHovered = false
    var isCritical = false
    var hasRule = true

    private var support: Support {
        if isCritical { return .critical }
        return isSelected || isHovered ? .card : .page
    }

    func body(content: Content) -> some View {
        content
            .fontWeight(isSelected || isCritical ? .bold : nil)
            .padding(.horizontal, DashboardTheme.margin - DashboardTheme.rowInset)
            .padding(.vertical, DashboardTheme.rowSpacing)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .leading) {
                if isSelected {
                    Rectangle()
                        .fill(support.ink)
                        .frame(width: DashboardTheme.Stroke.selected)
                        .padding(.vertical, 6)
                        .padding(.leading, 3)
                }
            }
            .onSupport(support)
            .overlay(alignment: .bottom) { if hasRule && !isCritical && !isSelected { Rule() } }
            .padding(.horizontal, DashboardTheme.rowInset)
            .contentShape(Rectangle())
    }
}

/// Ligne sélectionnable. `hasRule` : filet sous la ligne, inutile dans une liste déjà coupée en sections.
struct RowButtonStyle: ButtonStyle {
    let isSelected: Bool
    var hasRule = true

    func makeBody(configuration: Configuration) -> some View {
        RowBody(label: configuration.label, isSelected: isSelected, hasRule: hasRule)
    }

    private struct RowBody: View {
        let label: ButtonStyleConfiguration.Label
        let isSelected: Bool
        let hasRule: Bool
        @State private var isHovered = false

        var body: some View {
            label
                .modifier(RowStyle(isSelected: isSelected, isHovered: isHovered, hasRule: hasRule))
                .onHover { isHovered = $0 }
                .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
    }
}

// MARK: - Sélection au clavier

extension View {
    /// Flèches haut et bas dans une liste. `move` reçoit -1 ou +1.
    func arrowSelection(isFocused: FocusState<Bool>.Binding, move: @escaping (Int) -> Void) -> some View {
        modifier(ArrowSelection(isFocused: isFocused, move: move))
    }
}

private struct ArrowSelection: ViewModifier {
    let isFocused: FocusState<Bool>.Binding
    let move: (Int) -> Void

    func body(content: Content) -> some View {
        let list = content
            .focusable()
            .focused(isFocused)
            .onMoveCommand { direction in
                switch direction {
                case .up:   move(-1)
                case .down: move(1)
                default:    break
                }
            }
        // La barre de sélection indique déjà la position.
        if #available(macOS 14.0, *) {
            list.focusEffectDisabled()
        } else {
            list
        }
    }
}

extension Array where Element: Equatable {
    /// Élément voisin de `current`, sans dépasser les extrémités.
    func neighbor(of current: Element?, offset: Int) -> Element? {
        guard let current, let index = firstIndex(of: current) else { return first }
        return self[Swift.min(Swift.max(index + offset, 0), count - 1)]
    }
}

// MARK: - Presse-papiers

extension String {
    /// Copie cette chaîne dans le presse-papiers système.
    func copyToPasteboard() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(self, forType: .string)
    }
}

// MARK: - VoiceOver

enum Announcement {
    /// Annonce un message affiché hors du focus de VoiceOver.
    static func post(_ message: String) {
        guard !message.isEmpty else { return }
        NSAccessibility.post(
            element: NSApp as AnyObject,
            notification: .announcementRequested,
            userInfo: [
                .announcement: message,
                .priority: NSAccessibilityPriorityLevel.high.rawValue
            ])
    }
}
