import AppKit
import SwiftUI

/// Ce qu'il faut donner à un assistant pour qu'il lance Sillon.
nonisolated struct AssistantSetup {
    let program: String

    /// À taper dans un terminal, pour que Claude Code le connaisse dans tous les projets.
    var claudeCodeCommand: String {
        "claude mcp add --scope user sillon -- '\(program.replacing("'", with: "'\\''"))' \(AssistantServer.argument)"
    }

    /// Le format que partagent Claude, Cursor et la plupart des apps.
    var configuration: String {
        struct Server: Encodable { let command: String; let args: [String] }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try? encoder.encode(["mcpServers": ["sillon": Server(command: program, args: [AssistantServer.argument])]])
        return String(decoding: data ?? Data(), as: UTF8.self)
    }

    /// macOS lance d'un dossier provisoire une app téléchargée puis ouverte sans être déplacée : ce chemin ne durera pas.
    var isTemporary: Bool { program.contains("/AppTranslocation/") }
}

struct AssistantSettings: View {
    private let setup = AssistantSetup(program: Bundle.main.executablePath ?? "/Applications/Sillon.app/Contents/MacOS/Sillon")

    var body: some View {
        Form {
            Section {
                LabeledContent("Claude Code") { CopyButton(title: String(localized: "Copier la commande"), text: setup.claudeCodeCommand) }
                LabeledContent("Claude, Cursor et autres apps") { CopyButton(title: String(localized: "Copier la configuration"), text: setup.configuration) }
            } header: {
                Text("Un assistant IA peut chercher dans ta bibliothèque et corriger tes tags.")
            } footer: {
                HStack(alignment: .top) {
                    Text(
                        setup.isTemporary
                            ? String(localized: "Place d’abord Sillon dans le dossier Applications, puis rouvre-le : son emplacement actuel est provisoire.")
                            : String(localized: "Colle la commande dans le Terminal, ou la configuration dans les réglages MCP de l’app. ")
                                + String(localized: "L’assistant ne touche qu’aux morceaux de ta bibliothèque.")
                    )
                    Spacer()
                    GuideLink(.assistant)
                }
            }
            .disabled(setup.isTemporary)
        }
        .formStyle(.grouped)
    }
}

private struct CopyButton: View {
    let title: String
    let text: String
    @State private var isCopied = false

    var body: some View {
        Button(isCopied ? String(localized: "Copié") : title, systemImage: isCopied ? "checkmark" : "doc.on.doc") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            isCopied = true
        }
        .task(id: isCopied) {
            guard isCopied, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            isCopied = false
        }
    }
}
