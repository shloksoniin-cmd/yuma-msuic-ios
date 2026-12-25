import SwiftData
import SwiftUI
import YDS
import YumaAudioEngine
import YumaComponents
import YumaCore
import YumaPersistence

private enum LibrarySegment: String, CaseIterable, Identifiable {
    case favorites = "Favorites"
    case recent = "Recent"
    case local = "Local"

    var id: String { rawValue }
}

public struct LibraryView: View {
    @ObservedObject var container: AppContainer
    let colors: YumaColorScheme

    @Environment(\.modelContext) private var modelContext
    @State private var segment: LibrarySegment = .favorites
    @State private var likedSongs: [SongModel] = []
    @State private var recentSongs: [SongModel] = []
    @State private var localSongs: [SongModel] = []
    @State private var isImporterPresented = false
    @State private var importError: String?

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Library")
                        .font(.largeTitle.bold())
                        .foregroundStyle(colors.textPrimary)
                    Spacer()
                    Button {
                        isImporterPresented = true
                    } label: {
                        Label("Import", systemImage: "doc.badge.plus")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(colors.primary, in: Capsule())
                    }
                    .buttonStyle(YumaPressButtonStyle())
                }

                Picker("Section", selection: $segment) {
                    ForEach(LibrarySegment.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                if let importError = importError {
                    Text(importError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                let songs = activeSongs
                if songs.isEmpty {
                    emptyState
                } else {
                    VStack(spacing: YDSTokens.segmentGap) {
                        ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                            let position = YumaSegmentPosition.from(index: index, count: songs.count)
                            Button {
                                play(song, from: songs)
                            } label: {
                                HStack(spacing: 12) {
                                    YumaArtworkView(
                                        url: song.thumbnailUrl.flatMap(URL.init(string:)),
                                        size: 50,
                                        cornerRadius: 10,
                                        tint: colors.primary
                                    )
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(song.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(colors.textPrimary)
                                            .lineLimit(1)
                                        Text(song.isLocal ? "Local File" : (song.albumName ?? "Track"))
                                            .font(.caption)
                                            .foregroundStyle(colors.textSecondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    if song.liked {
                                        Image(systemName: "heart.fill")
                                            .font(.caption)
                                            .foregroundStyle(colors.primary)
                                    }
                                }
                                .padding(.horizontal, 12)
                                .frame(maxWidth: .infinity, minHeight: 68)
                                .yumaGlassCard(position: position, colors: colors)
                            }
                            .buttonStyle(YumaPressButtonStyle())
                        }
                    }
                }
            }
            .padding(.horizontal, YDSTokens.screenHorizontalPadding)
            .padding(.top, 12)
            .padding(.bottom, 160)
        }
        .onAppear(perform: reload)
        .onChange(of: segment) { _, _ in reload() }
        .fileImporter(
            isPresented: $isImporterPresented,
            allowedContentTypes: LocalMediaImporter.supportedContentTypes,
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case let .success(urls):
                guard let url = urls.first else { return }
                Task { await handleImport(url: url) }
            case let .failure(error):
                importError = error.localizedDescription
            }
        }
    }

    private var activeSongs: [SongModel] {
        switch segment {
        case .favorites: return likedSongs
        case .recent: return recentSongs
        case .local: return localSongs
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: segment == .local ? "folder.badge.plus" : "music.note.list")
                .font(.system(size: 32))
                .foregroundStyle(colors.textSecondary)
            Text(segment == .local
                 ? "Import FLAC, ALAC, WAV, MP3, AAC, or Dolby Atmos files."
                 : "No tracks here yet.")
                .font(.subheadline)
                .foregroundStyle(colors.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(32)
        .frame(maxWidth: .infinity)
        .yumaGlassCard(position: .single, colors: colors)
    }

    private func reload() {
        let songRepo = SongRepository(context: modelContext)
        let historyRepo = HistoryAndAnalyticsRepository(context: modelContext)
        likedSongs = (try? songRepo.likedSongs()) ?? []
        recentSongs = (try? historyRepo.quickPicks(limit: 40)) ?? []
        localSongs = (try? songRepo.localSongs()) ?? []
    }

    private func handleImport(url: URL) async {
        importError = nil
        do {
            let imported = try await LocalMediaImporter.importTrack(
                from: url,
                copyToLibrary: true,
                allowSpatialPassthrough: container.preferences.spatialAtmosPassthrough
            )
            let songRepo = SongRepository(context: modelContext)
            let model = SongModel(
                id: imported.track.id,
                title: imported.track.title,
                duration: Int(imported.track.durationSeconds),
                albumName: imported.track.album,
                isLocal: true,
                localBookmarkData: Data(imported.url.path.utf8)
            )
            try? songRepo.upsert(model)
            segment = .local
            reload()
            await container.playback.playLocal(imported)
        } catch {
            importError = error.localizedDescription
        }
    }

    private func play(_ song: SongModel, from list: [SongModel]) {
        if song.isLocal,
           let pathData = song.localBookmarkData,
           let path = String(data: pathData, encoding: .utf8) {
            let url = URL(fileURLWithPath: path)
            Task {
                if let imported = try? await LocalMediaImporter.importTrack(
                    from: url,
                    copyToLibrary: false,
                    allowSpatialPassthrough: container.preferences.spatialAtmosPassthrough
                ) {
                    await container.playback.playLocal(imported)
                }
            }
            return
        }
        let tracks = list.map {
            TrackSummary(
                id: $0.id,
                title: $0.title,
                artist: $0.albumName ?? "YouTube Music",
                album: $0.albumName,
                durationSeconds: TimeInterval($0.duration),
                artworkURL: $0.thumbnailUrl.flatMap(URL.init(string:)),
                isExplicit: $0.explicit,
                source: $0.isLocal ? .local : .ytMusic
            )
        }
        if let selected = tracks.first(where: { $0.id == song.id }) {
            container.playTrack(selected, fromQueue: tracks, context: modelContext)
        }
    }
}
