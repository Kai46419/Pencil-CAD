import Security
import SwiftUI

@main
struct PencilCADApp: App {
    @StateObject private var projects = ProjectStore()

    init() {
        // KI-Assistent entfernt (Kai): früher gespeicherten Claude-API-Schlüssel aus dem Schlüsselbund löschen
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "PencilCAD",
            kSecAttrAccount as String: "anthropic-api-key",
        ]
        SecItemDelete(query as CFDictionary)
        // Build 162: Absturz-Diagnose (Diagnose/CrashLog.swift)
        CrashLog.start()
        // Build 178: eigene Schriften anmelden, bevor ein Projekt seine Texte lädt
        FontLibrary.registerAll()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(projects)
                .onAppear {
                    // Schütteln öffnet keinen „Rückgängig“-Dialog (Kai). Kein Info.plist-Schlüssel dafür: die
                    // Eigenschaft gilt nur zur Laufzeit; hier statt in init, weil UIApplication.shared dort noch fehlt.
                    UIApplication.shared.applicationSupportsShakeToEdit = false
                }
        }
    }
}

/// Startseite oder geöffnetes Projekt.
struct RootView: View {
    @EnvironmentObject private var projects: ProjectStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var workspace: Workspace?

    var body: some View {
        content
            // Build 162: im Vordergrund oder nicht – danach entscheidet der nächste Start, ob es ein Absturz war
            .onChange(of: scenePhase, initial: true) { _, phase in
                let state = phase == .active ? "aktiv" : (phase == .background ? "hintergrund" : "inaktiv")
                CrashLog.setState(state)
                CrashLog.note("App \(state)")
            }
    }

    @ViewBuilder private var content: some View {
        if let workspace {
            WorkspaceView(workspace: workspace) {
                workspace.model.commitPreview()
                workspace.saveThumbnail()
                // C4 (Build 41): laufenden STL-/3MF-Import abbrechen; danach speichert dieses Modell nicht mehr
                workspace.model.close()
                // Sauber geschlossen: keine Hänger-Marke übrig lassen (HangGuard.swift)
                HangGuard.clear(in: workspace.project.folder)
                projects.touch(workspace.project.id)
                self.workspace = nil
                Workspace.resetLengthUnit()
            }
            .id(workspace.project.id)
        } else {
            HomeView(open: { project, importURL in
                openProject(project, importURL: importURL)
            }, openSafely: { project in
                // „Sicher öffnen“: wie nach einem Hänger – das letzte Feature wird unterdrückt
                HangGuard.requestSafeOpen(in: project.folder)
                openProject(project, importURL: nil)
            })
        }
    }

    /// Projekt öffnen. Hänger-Schutz (HangGuard.swift): Marke vor dem Laden, gelöscht, sobald der Arbeitsbereich
    /// dargestellt ist. Liegt beim Öffnen noch eine alte Marke, öffnet das Projekt im sicheren Modus.
    @MainActor
    private func openProject(_ project: Project, importURL: URL?) {
        let folder = project.folder
        let leftover = HangGuard.marker(in: folder)
        HangGuard.beginOpen(in: folder)
        let size = CrashLog.folderSize(folder)
        CrashLog.note("Projekt wird geöffnet\(leftover == nil ? "" : " (sicherer Modus)"): Ordner \(size.megabytes) MB in "
            + "\(size.files) Dateien, frei \(CrashLog.freeDiskGB) GB")
        let openStart = Date()
        let opened = Workspace(project: project, safeOpen: leftover)
        CrashLog.note("Projekt offen: \(opened.model.bodies.count) Körper, \(opened.model.features.count) Features, "
            + "\(opened.model.joints.count) Gelenke, \(opened.model.mesh.indices.count / 3) Dreiecke")
        if let importURL, MeshFileReader.extensions.contains(importURL.pathExtension.lowercased()) {
            opened.model.importMesh(from: importURL) { opened.send(.fitAll) }
        } else if let importURL {
            opened.model.importSTEP(from: importURL)
            opened.send(.fitAll)
        }
        workspace = opened
        // Läuft erst, wenn der Hauptthread nach der ersten Darstellung wieder frei ist
        let store = projects
        Task { @MainActor in
            // Build 163: Zeit bis zum ersten freien Moment nach der Darstellung; dauert es lange, entsteht ein Bericht
            let seconds = Date().timeIntervalSince(openStart)
            CrashLog.note(String(format: "Projekt dargestellt nach %.1f s", seconds))
            if seconds > 6 { CrashLog.snapshot(String(format: "Langsames Öffnen (%.0f s)", seconds)) }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            HangGuard.endOpen(in: folder)
            store.markerRevision += 1
        }
    }
}
