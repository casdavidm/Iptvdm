import SwiftUI

/// Ficha de una serie: portada, sinopsis, temporadas y lista de episodios
struct SeriesDetailView: View {
    @ObservedObject var iptv: IPTVManager
    let series: XtreamChannel
    /// Reproduce el episodio elegido y cierra la ficha
    let onPlay: (XtreamChannel) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var detail: SeriesDetail? = nil
    @State private var errorText: String? = nil
    @State private var selectedSeason: Int = 1
    @State private var showFullPlot = false

    private var episodes: [SeriesEpisode] {
        detail?.episodes[selectedSeason] ?? []
    }

    private var plot: String? {
        detail?.plot ?? series.plot
    }

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()

            VStack(spacing: 0) {
                // MARK: - Barra superior
                HStack {
                    RetroCircleButton(icon: "chevron.down", label: "Cerrar") { dismiss() }
                    Spacer()
                    Text("SERIE")
                        .font(.system(size: 12, weight: .semibold))
                        .tracking(3)
                        .foregroundColor(Color.appTextPrimary)
                    Spacer()
                    RetroCircleButton(
                        icon: iptv.isFavorite(series) ? "star.fill" : "star",
                        label: iptv.isFavorite(series) ? "Quitar de favoritos" : "Añadir a favoritos"
                    ) {
                        hapticTap()
                        iptv.toggleFavorite(series)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 12)

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        headerCard
                        content
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 40)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear(perform: load)
    }

    // MARK: - Portada y sinopsis

    private var headerCard: some View {
        HStack(alignment: .top, spacing: 16) {
            PosterView(url: detail?.cover ?? series.logoUrl, kind: .series, cornerRadius: 14)
                .frame(width: 110, height: 165)
                .shadow(color: Color.black.opacity(0.5), radius: 10, x: 0, y: 8)

            VStack(alignment: .leading, spacing: 8) {
                Text(series.name)
                    .font(.retro(22))
                    .foregroundColor(Color.appTextPrimary)
                    .lineLimit(3)

                Text(metaLine)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(Color.appTextSecondary)
                    .lineLimit(2)

                if let plot = plot {
                    Text(plot)
                        .font(.system(size: 12))
                        .foregroundColor(Color.appTextPrimary.opacity(0.85))
                        .lineLimit(showFullPlot ? nil : 5)
                        .onTapGesture {
                            withAnimation(.easeInOut(duration: 0.2)) { showFullPlot.toggle() }
                        }
                }
            }
        }
    }

    private var metaLine: String {
        var parts: [String] = []
        if let year = detail?.releaseDate?.prefix(4), !year.isEmpty { parts.append(String(year)) }
        if let genre = detail?.genre { parts.append(genre) } else { parts.append(series.category) }
        if let detail = detail, !detail.seasons.isEmpty {
            parts.append(detail.seasons.count == 1 ? "1 temporada" : "\(detail.seasons.count) temporadas")
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Temporadas y episodios

    @ViewBuilder
    private var content: some View {
        if let errorText = errorText {
            VStack(spacing: 14) {
                EmptyStateView(icon: "wifi.exclamationmark", title: errorText)
                Button("Reintentar", action: load)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Color.appBackground)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .neumorphicRaised(Capsule(), fill: Color.appAccent, shadowRadius: 6)
                    .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity)
        } else if detail == nil {
            HStack(spacing: 10) {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: Color.appAccent))
                Text("Cargando episodios…")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(Color.appTextSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 30)
        } else if let detail = detail, detail.seasons.isEmpty {
            EmptyStateView(icon: "rectangle.stack.badge.minus", title: "Esta serie aún no tiene episodios.")
        } else if let detail = detail {
            if detail.seasons.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(detail.seasons, id: \.self) { season in
                            let isSelected = season == selectedSeason
                            Button(action: {
                                hapticTap()
                                selectedSeason = season
                            }) {
                                Text("Temporada \(season)")
                                    .font(.system(size: 13, weight: isSelected ? .bold : .medium))
                                    .foregroundColor(isSelected ? Color.appBackground : Color.appTextSecondary)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 9)
                            }
                            .buttonStyle(.plain)
                            .neumorphicRaised(Capsule(), fill: isSelected ? Color.appAccent : Color.appCard, shadowRadius: 6)
                        }
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 2)
                }
            } else {
                SectionLabel(text: "Temporada \(selectedSeason)")
            }

            LazyVStack(spacing: 12) {
                ForEach(episodes) { episode in
                    episodeRow(episode)
                }
            }
        }
    }

    private func episodeRow(_ episode: SeriesEpisode) -> some View {
        let isCurrent = iptv.selectedChannel?.id == "ep-\(episode.id)"

        return Button(action: {
            hapticTap()
            onPlay(iptv.playableEpisode(episode, of: series))
            dismiss()
        }) {
            HStack(spacing: 12) {
                ZStack {
                    PosterView(url: episode.imageUrl ?? detail?.cover ?? series.logoUrl, kind: .series, isSelected: isCurrent, cornerRadius: 10)
                    Image(systemName: isCurrent ? "speaker.wave.2.fill" : "play.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Color.appBackground)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Color.appAccent))
                }
                .frame(width: 112, height: 63)

                VStack(alignment: .leading, spacing: 4) {
                    Text("E\(episode.number) · \(episode.title)")
                        .font(.retro(15))
                        .foregroundColor(isCurrent ? Color.appAccent : Color.appTextPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if let duration = episode.duration {
                        Text(formatDuration(duration))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(Color.appTextSecondary)
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(10)
            .neumorphicRaised(RoundedRectangle(cornerRadius: 18, style: .continuous), shadowRadius: 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Episodio \(episode.number): \(episode.title)")
    }

    /// "00:22:27" → "22 min", "01:05:00" → "1 h 5 min"
    private func formatDuration(_ raw: String) -> String {
        let parts = raw.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 3 else { return raw }
        let hours = parts[0], minutes = parts[1]
        if hours > 0 { return minutes > 0 ? "\(hours) h \(minutes) min" : "\(hours) h" }
        return "\(max(minutes, 1)) min"
    }

    // MARK: - Carga

    private func load() {
        guard let seriesId = series.seriesId else {
            errorText = "No se encontró el identificador de la serie."
            return
        }
        errorText = nil
        iptv.fetchSeriesDetail(seriesId: seriesId) { result in
            switch result {
            case .success(let loaded):
                detail = loaded
                // Abrir en la temporada del episodio que se está viendo, si es de esta serie
                if let current = iptv.selectedChannel, current.kind == .episode, current.seriesId == seriesId,
                   let season = loaded.episodes.first(where: { $0.value.contains { "ep-\($0.id)" == current.id } })?.key {
                    selectedSeason = season
                } else {
                    selectedSeason = loaded.seasons.first ?? 1
                }
            case .failure(let error):
                errorText = "No se pudieron cargar los episodios: \(error.localizedDescription)"
            }
        }
    }
}
