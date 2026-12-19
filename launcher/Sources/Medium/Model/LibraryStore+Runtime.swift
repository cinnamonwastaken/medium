import Foundation

/// Runtime download: one package (ci/build-runtime.sh), checked by size and SHA-256 and for
/// arm64-only Mach-Os before anything is replaced.
extension LibraryStore {
    var runtimeSourceConfigured: Bool { RuntimeInstaller.manifestURL != nil }

    /// A newer package than the installed one, or any package while none is installed.
    var runtimeUpdateAvailable: Bool {
        guard let offer = runtimeOffer else { return false }
        guard let installed = installedRuntime else { return true }
        return offer.version.compare(installed.version, options: .numeric) == .orderedDescending
    }

    /// Reads manifest.json (a few hundred bytes); quiet when there is no source or no network.
    func checkForRuntime() async {
        guard let url = RuntimeInstaller.manifestURL, !runtimeInstall.isBusy else { return }
        runtimeOffer = try? await RuntimeInstaller.fetchManifest(url)
    }

    /// Downloads and installs the package from the configured source.
    func downloadRuntime() {
        guard !runtimeInstall.isBusy else { return }
        runtimeTask = Task {
            do {
                guard let url = RuntimeInstaller.manifestURL else { throw RuntimeInstallError.noSource }
                runtimeInstall = .checking
                let manifest = try await RuntimeInstaller.fetchManifest(url)
                runtimeOffer = manifest
                runtimeInstall = .downloading(received: 0, total: manifest.size)
                let download = RuntimeDownload { [weak self] received, total in
                    Task { @MainActor in
                        guard let self, case .downloading = self.runtimeInstall else { return }
                        self.runtimeInstall = .downloading(received: received, total: total > 0 ? total : manifest.size)
                    }
                }
                let file = try await download.run(url.deletingLastPathComponent().appending(path: manifest.file))
                defer { try? FileManager.default.removeItem(at: file) }
                try await finishInstall(file, manifest)
            } catch {
                fail(error)
            }
        }
    }

    /// Installs a package built locally; manifest.json must sit next to it.
    func installRuntime(from archive: URL) {
        guard !runtimeInstall.isBusy else { return }
        runtimeTask = Task {
            do {
                let manifestFile = archive.deletingLastPathComponent().appending(path: "manifest.json")
                guard let data = try? Data(contentsOf: manifestFile) else { throw RuntimeInstallError.noManifestNextToFile }
                var manifest = try RuntimeInstaller.decode(data)
                manifest.file = archive.lastPathComponent
                try await finishInstall(archive, manifest)
            } catch {
                fail(error)
            }
        }
    }

    func cancelRuntimeInstall() {
        runtimeTask?.cancel()
    }

    private func finishInstall(_ file: URL, _ manifest: RuntimeManifest) async throws {
        runtimeInstall = .verifying
        try await Task.detached(priority: .userInitiated) { try RuntimeInstaller.verify(file, against: manifest) }.value
        try Task.checkCancellation()
        runtimeInstall = .installing
        try await Task.detached(priority: .userInitiated) { try RuntimeInstaller.install(file, version: manifest.version) }.value
        installedRuntime = RuntimeInstaller.installed
        refreshSystem()
        runtimeInstall = .done(manifest.version)
        prepareBottles()
    }

    private func fail(_ error: Error) {
        runtimeInstall = error is CancellationError ? .idle : .failed(error.localizedDescription)
    }

    /// Bottles created while Wine was missing get their Wine setup now, one after another.
    func prepareBottles() {
        let pending = bottles.filter(GameLauncher.needsSetUp)
        guard !pending.isEmpty else { return }
        busy.insert("bottles")
        Task.detached(priority: .utility) {
            for b in pending { try? GameLauncher.setUp(b) }
            await MainActor.run { _ = self.busy.remove("bottles") }
        }
    }
}
