import SwiftUI
import UIKit

struct CoverImageView: View {
    let url: URL?
    let title: String
    var cornerRadius: CGFloat = 12

    var body: some View {
        Group {
            if let url, url.isFileURL {
                if let image = UIImage(contentsOfFile: url.path) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    placeholder
                }
            } else {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case let .success(image):
                        image.resizable().scaledToFill()
                    case .failure, .empty:
                        placeholder
                    @unknown default:
                        AppTheme.surfaceElevated
                    }
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(AppTheme.hairline, lineWidth: 1)
        )
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(
                colors: [AppTheme.surfaceElevated, AppTheme.accent.opacity(0.22)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            VStack(spacing: 6) {
                Image(systemName: "book.closed.fill")
                    .font(.title2)
                    .foregroundStyle(AppTheme.accent.opacity(0.75))
                Text(title)
                    .font(.system(.caption2, design: .serif))
                    .foregroundStyle(AppTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .padding(.horizontal, 6)
            }
        }
    }
}

struct BookCardView: View {
    let book: AudiobookSummary
    var width: CGFloat = 148

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                CoverImageView(url: book.coverURL, title: book.title, cornerRadius: 12)
                    .frame(width: width, height: width)

                HStack(spacing: 4) {
                    if let level = book.level, !level.isEmpty {
                        Text(level)
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                    if book.hasEbook == true {
                        Image(systemName: "book.pages.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(AppTheme.onAccent)
                            .padding(5)
                            .background(AppTheme.accent, in: Circle())
                    }
                }
                .padding(7)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(book.title)
                    .font(.system(.subheadline, design: .serif, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Text(book.displayAuthor)
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
            }
        }
        .frame(width: width, alignment: .leading)
    }
}

struct BookRowView: View {
    let book: AudiobookSummary

    var body: some View {
        HStack(spacing: 14) {
            CoverImageView(url: book.coverURL, title: book.title, cornerRadius: 10)
                .frame(width: 64, height: 64)

            VStack(alignment: .leading, spacing: 4) {
                Text(book.title)
                    .font(.system(.body, design: .serif, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(2)

                Text(book.displayAuthor)
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)

                HStack(spacing: 8) {
                    if let duration = book.formattedDuration {
                        Label(duration, systemImage: "clock")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    if book.hasEbook == true {
                        Label("Read-Along", systemImage: "book.pages")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(AppTheme.accent)
                    }
                    if let level = book.level, !level.isEmpty {
                        Text(level)
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(AppTheme.surfaceElevated, in: Capsule())
                            .foregroundStyle(AppTheme.primaryText)
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }
}

struct SectionHeaderView: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(.title3, design: .serif, weight: .bold))
                .foregroundStyle(AppTheme.primaryText)
            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal)
    }
}

struct MiniPlayerBar: View {
    @EnvironmentObject private var player: AudioPlayerManager
    let onTap: () -> Void

    var body: some View {
        if let book = player.currentBook, let track = player.currentTrack {
            VStack(spacing: 0) {
                GeometryReader { geo in
                    let frac = player.duration > 0 ? min(max(player.currentTime / player.duration, 0), 1) : 0
                    ZStack(alignment: .leading) {
                        Rectangle().fill(AppTheme.hairline)
                        Rectangle()
                            .fill(AppTheme.accent)
                            .frame(width: geo.size.width * frac)
                    }
                }
                .frame(height: 2.5)

                HStack(spacing: 4) {
                    Button(action: onTap) {
                        HStack(spacing: 10) {
                            CoverImageView(url: book.coverURL, title: book.title, cornerRadius: 8)
                                .frame(width: 44, height: 44)
                                .accessibilityHidden(true)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(book.title)
                                    .font(.system(.subheadline, design: .serif, weight: .semibold))
                                    .foregroundStyle(AppTheme.primaryText)
                                    .lineLimit(1)
                                Text(track.title)
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.secondaryText)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Now Playing, \(book.title), \(track.title)")

                    Button {
                        player.skipBackward()
                    } label: {
                        Image(systemName: "gobackward.15")
                            .font(.title3)
                            .foregroundStyle(AppTheme.primaryText)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }

                    Button {
                        player.togglePlayPause()
                    } label: {
                        if player.isBuffering {
                            ProgressView()
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        } else {
                            Image(systemName: player.isPlaybackRequested ? "pause.fill" : "play.fill")
                                .font(.title2)
                                .foregroundStyle(AppTheme.accent)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                    }
                    .accessibilityLabel(player.isPlaybackRequested ? "Pause" : "Play")
                }
                .buttonStyle(AppPressStyle())
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(AppTheme.hairline, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
        }
    }
}
