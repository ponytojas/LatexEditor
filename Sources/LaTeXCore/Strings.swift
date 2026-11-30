import Foundation

/// User-facing text for completion kinds, diagnostics and the editor's completion list.
/// English and Spanish are built in, in code, so hosts need not ship resource bundles.
/// `preferred(for:)` follows the app's localization; hosts can replace any value.
public struct LaTeXStrings: Sendable {
    public var completionKind: @Sendable (LaTeXCompletion.Kind) -> String
    public var diagnostic: @Sendable (LaTeXDiagnostic.Kind) -> String
    /// The accessibility label of the completion list.
    public var completionListLabel: String
    /// The VoiceOver announcement for a selected choice: its label, 1-based position and count.
    public var completionAnnouncement: @Sendable (_ label: String, _ position: Int, _ count: Int) -> String

    public init(completionKind: @escaping @Sendable (LaTeXCompletion.Kind) -> String,
                diagnostic: @escaping @Sendable (LaTeXDiagnostic.Kind) -> String,
                completionListLabel: String,
                completionAnnouncement: @escaping @Sendable (String, Int, Int) -> String) {
        self.completionKind = completionKind
        self.diagnostic = diagnostic
        self.completionListLabel = completionListLabel
        self.completionAnnouncement = completionAnnouncement
    }

    public static let english = LaTeXStrings(
        completionKind: { kind in
            switch kind {
            case .command: "command"
            case .environment: "environment"
            case .label: "label"
            case .citation: "citation"
            }
        },
        diagnostic: { kind in
            switch kind {
            case .unclosedGroup: "Unclosed brace"
            case .unexpectedGroupClose: "Unexpected closing brace"
            case .unclosedEnvironment(let name): "\\begin{\(name)} is not closed"
            case .unexpectedEnvironmentEnd(let name): "\\end{\(name)} has no matching \\begin"
            case .unclosedLiteral(let name): "\(name) runs to the end of the document"
            }
        },
        completionListLabel: "Completions",
        completionAnnouncement: { label, position, count in "\(label), \(position) of \(count)" }
    )

    public static let spanish = LaTeXStrings(
        completionKind: { kind in
            switch kind {
            case .command: "comando"
            case .environment: "entorno"
            case .label: "etiqueta"
            case .citation: "cita"
            }
        },
        diagnostic: { kind in
            switch kind {
            case .unclosedGroup: "Llave sin cerrar"
            case .unexpectedGroupClose: "Llave de cierre inesperada"
            case .unclosedEnvironment(let name): "\\begin{\(name)} no está cerrado"
            case .unexpectedEnvironmentEnd(let name): "\\end{\(name)} no tiene un \\begin correspondiente"
            case .unclosedLiteral(let name): "\(name) llega hasta el final del documento"
            }
        },
        completionListLabel: "Sugerencias",
        completionAnnouncement: { label, position, count in "\(label), \(position) de \(count)" }
    )

    /// The built-in strings for the first supported language in `languages`, or English.
    /// The default uses the main bundle's localizations, so the text matches the app's UI.
    public static func preferred(for languages: [String] = Bundle.main.preferredLocalizations) -> LaTeXStrings {
        for language in languages {
            switch Locale(identifier: language).language.languageCode?.identifier {
            case "es": return .spanish
            case "en": return .english
            default: continue
            }
        }
        return .english
    }
}
