import InnerTube
import SwiftData
import SwiftUI
import YDS
import YumaComponents
import YumaCore
import YumaPersistence

private enum SearchChipFilter: String, CaseIterable, Identifiable {
    case songs = "Songs"
    case albums = "Albums"
    case artists = "Artists"
    case playlists = "Playlists"

    var id: String { rawValue }

    var innerTubeFilter: InnerTubeSearchFilter {
        switch self {
        case .songs: return .songs
        case .albums: return .albums
        case .artists: return .artists
        case .playlists: return .featuredPlaylists
        }
    }
}

public struct SearchView: View {
    @ObservedObject var container: AppContainer
    let colors: YumaColorScheme

    @Environment(\.modelContext) private var modelContext
    @State private var query: String = ""
    @State private var selectedFilter: SearchChipFilter = .songs
    @State private var results: [TrackSummary] = []
    @State private var recentQueries: [SearchHistoryEntry] = []
    @State private var isSearching = false
    @State private var errorMessage: String?

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Search")
                    .font(.largeTitle.bold())
                    .foregroundStyle(colors.textPrimary)

                searchField
                filterChips

                if isSearching {
                    ProgressView()
                        .tint(colors.primary)
                        .frame(maxWidth: .infinity, minHeight: 80)
                } else if let errorMessage = errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(colors.textSecondary)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .yumaGlassCard(position: .single, colors: colors)
                } else if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    recentSearchesSection
                } else {
                    resultsList
                }
            }
            .padding(.horizontal, YDSTokens.screenHorizontalPadding)
            .padding(.top, 12)
            .padding(.bottom, 160)
        }
        .onAppear(perform: reloadRecent)
        .onChange(of: selectedFilter) { _, _ in
            if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                Task { await performSearch() }
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(colors.textSecondary)
            TextField("Songs, artists, albums…", text: $query)
                .foregroundStyle(colors.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit {
                    Task { await performSearch() }
                }
            if !query.isEmpty {
                Button {
                    query = ""
                    results = []
                    errorMessage = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(colors.textSecondary)
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
        .yumaGlassCard(position: .single, colors: colors)
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(SearchChipFilter.allCases) { chip in
                    let active = selectedFilter == chip
                    Button {
                        withAnimation(YumaMotion.spatialSnappy) {
                            selectedFilter = chip
                        }
                    } label: {
                        Text(chip.rawValue)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(active ? .white : colors.textPrimary)
                            .padding(.horizontal, 14)
                            .frame(height: 36)
                            .background(
                                active ? colors.primary : colors.glassBackground,
                                in: RoundedRectangle(cornerRadius: active ? 12 : 18, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: active ? 12 : 18, style: .continuous)
                                    .strokeBorder(Color.white.opacity(active ? 0.25 : 0.14), lineWidth: 0.7)
                            )
                    }
                    .buttonStyle(YumaPressButtonStyle())
                }
            }
        }
    }

    private var recentSearchesSection: some View {
        VStack(alignment: .leading, spacing: YDSTokens.segmentGap) {
            if !recentQueries.isEmpty {
                Text("Recent Searches")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(colors.textSecondary)
                    .padding(.horizontal, 4)

                ForEach(Array(recentQueries.enumerated()), id: \.element.query) { index, entry in
                    let position = YumaSegmentPosition.from(index: index, count: recentQueries.count)
                    Button {
                        query = entry.query
                        Task { await performSearch() }
                    } label: {
                        HStack {
                            Image(systemName: "clock")
                                .foregroundStyle(colors.textSecondary)
                            Text(entry.query)
                                .font(.body)
                                .foregroundStyle(colors.textPrimary)
                            Spacer()
                            Image(systemName: "arrow.up.left")
                                .font(.caption)
                                .foregroundStyle(colors.textSecondary)
                        }
                        .padding(.horizontal, 16)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .yumaGlassCard(position: position, colors: colors)
                    }
                    .buttonStyle(YumaPressButtonStyle())
                }
            } else {
                Text("Search YouTube Music catalog to start listening.")
                    .font(.subheadline)
                    .foregroundStyle(colors.textSecondary)
                    .padding(.top, 20)
            }
        }
    }

    private var resultsList: some View {
        VStack(spacing: YDSTokens.segmentGap) {
            ForEach(Array(results.enumerated()), id: \.element.id) { index, track in
                let position = YumaSegmentPosition.from(index: index, count: results.count)
                Button {
                    container.playTrack(track, fromQueue: results, context: modelContext)
                } label: {
                    HStack(spacing: 12) {
                        YumaArtworkView(url: track.artworkURL, size: 50, cornerRadius: 10, tint: colors.primary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(colors.textPrimary)
                                .lineLimit(1)
                            Text(track.artist)
                                .font(.caption)
                                .foregroundStyle(colors.textSecondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "play.fill")
                            .font(.caption)
                            .foregroundStyle(colors.textSecondary)
                    }
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 68)
                    .yumaGlassCard(position: position, colors: colors)
                }
                .buttonStyle(YumaPressButtonStyle())
            }
        }
    }

    private func reloadRecent() {
        let history = HistoryAndAnalyticsRepository(context: modelContext)
        recentQueries = (try? history.recentSearchQueries(limit: 15)) ?? []
    }

    private func performSearch() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSearching = true
        errorMessage = nil
        defer { isSearching = false }

        let history = HistoryAndAnalyticsRepository(context: modelContext)
        try? history.addSearchQuery(trimmed)
        reloadRecent()

        do {
            let (items, _) = try await container.innerTube.search(
                query: trimmed,
                filter: selectedFilter.innerTubeFilter,
                continuation: nil
            )
            results = items
        } catch {
            errorMessage = error.localizedDescription
            results = []
        }
    }
}
