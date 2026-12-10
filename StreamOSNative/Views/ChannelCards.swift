import SwiftUI

// MARK: - Tarjeta de canal (lista), estilo retro-moderno

struct ChannelListRow: View {
    let channel: XtreamChannel
    let isSelected: Bool
    let isPlaying: Bool
    let isFavorite: Bool
    /// Toca la tarjeta: selecciona el canal
    let onSelect: () -> Void
    /// Toca el botón circular: reproduce o pausa el canal actual, o selecciona otro
    let onPlayTapped: () -> Void
    let onToggleFavorite: () -> Void

    private var isActive: Bool { isSelected && isPlaying && channel.kind != .series }

    private var actionIcon: String {
        if channel.kind == .series { return "list.bullet" }
        return isActive ? "pause.fill" : "play.fill"
    }

    private var actionLabel: String {
        if channel.kind == .series { return "Ver episodios" }
        return isActive ? "Pausar" : "Reproducir"
    }

    private var playingText: String {
        if !isPlaying { return "EN PAUSA" }
        switch channel.kind {
        case .live: return "EN VIVO"
        case .series: return "VIENDO"
        default: return "REPRODUCIENDO"
        }
    }

    var body: some View {
        HStack(spacing: 14) {
            if channel.isLive {
                ChannelLogoView(logoUrl: channel.logoUrl, size: 56, isSelected: isSelected)
            } else {
                PosterView(url: channel.logoUrl, kind: channel.kind, isSelected: isSelected)
                    .frame(width: 52, height: 78)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(channel.name)
                    .font(.retro(17))
                    .foregroundColor(isSelected ? Color.appAccent : Color.appTextPrimary)
                    .lineLimit(1)

                Text(channel.category)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(Color.appTextSecondary)
                    .lineLimit(1)

                if isSelected {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(isPlaying ? Color.appAccent : Color.appTextSecondary)
                            .frame(width: 6, height: 6)
                        Text(playingText)
                            .font(.system(size: 10, weight: .bold))
                            .tracking(1)
                            .foregroundColor(isPlaying ? Color.appAccent : Color.appTextSecondary)
                    }
                }
            }

            Spacer(minLength: 4)

            Button(action: onToggleFavorite) {
                Image(systemName: isFavorite ? "star.fill" : "star")
                    .font(.system(size: 15))
                    .foregroundColor(isFavorite ? Color.appAccent : Color.appTextSecondary.opacity(0.7))
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isFavorite ? "Quitar de favoritos" : "Añadir a favoritos")

            Button(action: onPlayTapped) {
                Image(systemName: actionIcon)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(isActive ? Color.appBackground : Color.appAccent)
                    .offset(x: isActive || channel.kind == .series ? 0 : 1)
                    .frame(width: 42, height: 42)
            }
            .buttonStyle(.plain)
            .neumorphicRaised(Circle(), fill: isActive ? Color.appAccent : Color.appCard, shadowRadius: 6)
            .accessibilityLabel(actionLabel)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .neumorphicRaised(RoundedRectangle(cornerRadius: 22, style: .continuous), shadowRadius: 9)
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.appAccent.opacity(isSelected ? 0.6 : 0), lineWidth: 1.5)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
    }
}

// MARK: - Tarjeta de canal (cuadrícula)

struct ChannelGridCard: View {
    let channel: XtreamChannel
    let isSelected: Bool
    let isPlaying: Bool
    let isFavorite: Bool
    let onSelect: () -> Void
    let onToggleFavorite: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                ChannelLogoView(logoUrl: channel.logoUrl, size: 46, isSelected: isSelected)

                Spacer()

                Button(action: onToggleFavorite) {
                    Image(systemName: isFavorite ? "star.fill" : "star")
                        .font(.system(size: 14))
                        .foregroundColor(isFavorite ? Color.appAccent : Color.appTextSecondary.opacity(0.7))
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isFavorite ? "Quitar de favoritos" : "Añadir a favoritos")
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(channel.name)
                    .font(.retro(15))
                    .foregroundColor(isSelected ? Color.appAccent : Color.appTextPrimary)
                    .lineLimit(2)
                    .frame(height: 36, alignment: .topLeading)

                HStack(spacing: 6) {
                    Text(channel.category)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(Color.appTextSecondary)
                        .lineLimit(1)

                    Spacer(minLength: 2)

                    if isSelected {
                        Circle()
                            .fill(isPlaying ? Color.appAccent : Color.appTextSecondary)
                            .frame(width: 6, height: 6)
                    }
                }
            }
        }
        .padding(14)
        .neumorphicRaised(RoundedRectangle(cornerRadius: 22, style: .continuous), shadowRadius: 9)
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.appAccent.opacity(isSelected ? 0.6 : 0), lineWidth: 1.5)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
    }
}

// MARK: - Póster de película o serie

struct PosterView: View {
    let url: String?
    var kind: MediaKind = .movie
    var isSelected: Bool = false
    var cornerRadius: CGFloat = 10

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Color.appBackground)

            if let url = url, let imageUrl = URL(string: url) {
                AsyncImage(url: imageUrl) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        fallbackIcon
                    }
                }
            } else {
                fallbackIcon
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(isSelected ? Color.appAccent.opacity(0.8) : Color.appBorder.opacity(0.6), lineWidth: isSelected ? 1.5 : 1)
        )
    }

    private var fallbackIcon: some View {
        Image(systemName: kind == .series ? "rectangle.stack" : "film")
            .font(.system(size: 18))
            .foregroundColor(isSelected ? Color.appAccent : Color.appTextSecondary)
    }
}

// MARK: - Tarjeta de póster (cuadrícula de películas y series)

struct PosterGridCard: View {
    let item: XtreamChannel
    let isSelected: Bool
    let isFavorite: Bool
    let onSelect: () -> Void
    let onToggleFavorite: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PosterView(url: item.logoUrl, kind: item.kind, isSelected: isSelected, cornerRadius: 14)
                .aspectRatio(2.0 / 3.0, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .overlay(alignment: .topTrailing) {
                    Button(action: onToggleFavorite) {
                        Image(systemName: isFavorite ? "star.fill" : "star")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(isFavorite ? Color.appAccent : Color.white)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Color.black.opacity(0.55)))
                    }
                    .buttonStyle(.plain)
                    .padding(6)
                    .accessibilityLabel(isFavorite ? "Quitar de favoritos" : "Añadir a favoritos")
                }
                .shadow(color: Color.black.opacity(0.5), radius: 8, x: 0, y: 6)

            Text(item.name)
                .font(.retro(13))
                .foregroundColor(isSelected ? Color.appAccent : Color.appTextPrimary)
                .lineLimit(2)
                .frame(height: 32, alignment: .topLeading)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
