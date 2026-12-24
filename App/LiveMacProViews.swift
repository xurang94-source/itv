#if os(macOS)
import AVKit
import SwiftUI
import TVCore

/// Horizontal timeline EPG grid for macOS Live TV playlists, reusing `LiveGuide` schedules.
struct LiveTimelineEPGView: View {
    let title: String
    let channels: [Channel]
    let guide: LiveGuide?
    let onPlay: (Channel) -> Void
    @Environment(\.dismiss) private var dismiss

    /// Layout constants for the horizontal timeline EPG grid.
    private enum Metrics {
        /// Width of the sticky left channel column.
        static let channelColumnWidth: CGFloat = 170
        /// Width per 30-minute timeline slot.
        static let halfHourWidth: CGFloat = 140
        /// Height of each channel schedule row.
        static let rowHeight: CGFloat = 54
        /// Square logo size inside the channel column.
        static let logoSize: CGFloat = 28
        /// Number of hours displayed ahead of the timeline anchor.
        static let visibleHours = 8
        /// Minimum rendered programme block width.
        static let minBlockWidth: CGFloat = 72
        /// Maximum channels rendered in the initial timeline view to keep scrolling snappy.
        static let maxChannels = 80
        /// Seconds in one hour.
        static let secondsPerHour: TimeInterval = 3600
        /// Seconds in one 30-minute slot.
        static let secondsPerHalfHour: TimeInterval = 1800
    }

    /// Rounded half-hour anchor starting 1 hour before now.
    private var timelineStart: Date {
        let now = Date()
        let calendar = Calendar.current
        let minute = calendar.component(.minute, from: now)
        let floored = calendar.date(bySetting: .minute, value: minute >= 30 ? 30 : 0, of: now) ?? now
        return floored.addingTimeInterval(-Metrics.secondsPerHour)
    }

    private var timelineEnd: Date {
        timelineStart.addingTimeInterval(TimeInterval(Metrics.visibleHours) * Metrics.secondsPerHour)
    }

    private var slots: [Date] {
        (0..<(Metrics.visibleHours * 2)).map { index in
            timelineStart.addingTimeInterval(TimeInterval(index) * Metrics.secondsPerHalfHour)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(title + " · " + L10n.text("EPG Timeline"), systemImage: "calendar.day.timeline.left")
                    .font(.title3.weight(.semibold))
                Spacer()
                Button(L10n.text("Done")) { dismiss() }
                    .controlButton(prominent: true)
                    .keyboardShortcut(.cancelAction)
            }
            if channels.isEmpty {
                ContentUnavailableView(L10n.text("No Channels"), systemImage: "tv")
            } else {
                ScrollView([.horizontal, .vertical]) {
                    VStack(alignment: .leading, spacing: 6) {
                        headerRow
                        ForEach(Array(channels.prefix(Metrics.maxChannels))) { channel in
                            channelRow(channel)
                        }
                    }
                    .padding(10)
                }
                .contentPanel(cornerRadius: 16)
            }
        }
        .padding(20)
        .frame(minWidth: 860, idealWidth: 980, minHeight: 560, idealHeight: 640)
        .glassSurface(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .presentationBackground(.clear)
    }

    private var headerRow: some View {
        HStack(spacing: 0) {
            Text(L10n.text("Channel"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: Metrics.channelColumnWidth, alignment: .leading)
                .padding(.horizontal, 10)
            ForEach(slots, id: \.self) { slot in
                Text(slot, format: .dateTime.hour().minute())
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: Metrics.halfHourWidth, alignment: .leading)
                    .padding(.leading, 6)
            }
        }
        .padding(.vertical, 6)
    }

    private func channelRow(_ channel: Channel) -> some View {
        let programmes = (guide?.schedule(for: channel) ?? []).filter {
            $0.end > timelineStart && $0.start < timelineEnd
        }
        let totalWidth = CGFloat(slots.count) * Metrics.halfHourWidth
        let totalSeconds = timelineEnd.timeIntervalSince(timelineStart)
        let nowOffset = CGFloat(Date().timeIntervalSince(timelineStart) / totalSeconds) * totalWidth

        return HStack(spacing: 0) {
            Button {
                dismiss()
                onPlay(channel)
            } label: {
                HStack(spacing: 8) {
                    ChannelLogo(channel: channel, size: Metrics.logoSize)
                    Text(channel.displayName)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .frame(width: Metrics.channelColumnWidth, height: Metrics.rowHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
                    .frame(width: totalWidth, height: Metrics.rowHeight - 6)

                if programmes.isEmpty {
                    Text(L10n.text("Live Broadcast"))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 10)
                } else {
                    ForEach(programmes, id: \.self) { programme in
                        let clampedStart = max(programme.start, timelineStart)
                        let clampedEnd = min(programme.end, timelineEnd)
                        let x = CGFloat(clampedStart.timeIntervalSince(timelineStart) / totalSeconds) * totalWidth
                        let rawWidth = CGFloat(clampedEnd.timeIntervalSince(clampedStart) / totalSeconds) * totalWidth
                        let width = max(Metrics.minBlockWidth, rawWidth - 4)
                        let isLiveNow = programme.start <= Date() && Date() < programme.end

                        Button {
                            dismiss()
                            onPlay(channel)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(programme.title)
                                    .font(.caption.weight(isLiveNow ? .semibold : .regular))
                                    .lineLimit(1)
                                Text(programme.start, format: .dateTime.hour().minute())
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 8)
                            .frame(width: width, height: Metrics.rowHeight - 10, alignment: .leading)
                            .glassSurface(
                                isLiveNow ? .regular.tint(Brand.accent.opacity(0.24)).interactive() : .regular.interactive(),
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)
                        .offset(x: x)
                    }
                }

                // Current wall-clock indicator line across the timeline.
                if nowOffset >= 0, nowOffset <= totalWidth {
                    Rectangle()
                        .fill(Color.red.opacity(0.8))
                        .frame(width: 2, height: Metrics.rowHeight)
                        .offset(x: nowOffset)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: totalWidth, height: Metrics.rowHeight, alignment: .leading)
        }
    }
}

/// 2×2 multi-view live wall for macOS with single active audio focus and built-in stream recording.
struct LiveMultiViewSheet: View {
    let channels: [Channel]
    let onOpenSingle: (Channel) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var slots: [Channel?] = Array(repeating: nil, count: Self.maxSlots)
    @State private var players: [AVPlayer?] = Array(repeating: nil, count: Self.maxSlots)
    @State private var activeAudioSlot = 0
    @State private var recorder = LiveStreamRecorder()

    /// Maximum simultaneous live streams supported in the 2×2 multi-view grid.
    private static let maxSlots = 4
    /// Maximum channels displayed inside each slot's quick channel picker menu.
    private static let maxMenuChannels = 60

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Label(L10n.text("Multi-View (2×2)"), systemImage: "rectangle.grid.2x2")
                    .font(.title3.weight(.semibold))
                Spacer()
                if let activeChannel = slots[activeAudioSlot] {
                    Button {
                        if recorder.isRecording {
                            recorder.stop()
                        } else {
                            recorder.start(channel: activeChannel)
                        }
                    } label: {
                        Label(
                            recorder.isRecording ? recorder.statusText : L10n.text("Record Active"),
                            systemImage: recorder.isRecording ? "stop.circle.fill" : "record.circle"
                        )
                    }
                    .controlButton(prominent: recorder.isRecording)
                }
                Button(L10n.text("Done")) { dismiss() }
                    .controlButton()
                    .keyboardShortcut(.cancelAction)
            }

            if let note = recorder.lastNotice {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(0..<Self.maxSlots, id: \.self) { index in
                    multiViewCell(index: index)
                }
            }
        }
        .padding(18)
        .frame(minWidth: 900, idealWidth: 1080, minHeight: 600, idealHeight: 680)
        .glassSurface(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .presentationBackground(.clear)
        .onAppear {
            for index in 0..<min(Self.maxSlots, channels.count) where slots[index] == nil {
                assign(channels[index], to: index)
            }
        }
        .onDisappear {
            // Stop and release every stream player and recording task on exit to prevent background traffic leaks.
            recorder.stop()
            for index in players.indices {
                players[index]?.pause()
                players[index]?.replaceCurrentItem(with: nil)
                players[index] = nil
            }
        }
    }

    private func multiViewCell(index: Int) -> some View {
        let isFocused = activeAudioSlot == index
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.black)

            if let player = players[index] {
                MultiViewPlayerSurface(player: player)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "tv")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text(L10n.text("Pick a Channel"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            HStack(spacing: 8) {
                Menu {
                    ForEach(Array(channels.prefix(Self.maxMenuChannels))) { channel in
                        Button(channel.displayName) { assign(channel, to: index) }
                    }
                    if slots[index] != nil {
                        Divider()
                        Button(L10n.text("Clear Slot"), role: .destructive) { clearSlot(index) }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: isFocused ? "speaker.wave.2.fill" : "speaker.slash.fill")
                            .font(.caption2)
                        Text(slots[index]?.displayName ?? L10n.text("Channel %lld", index + 1))
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .glassSurface(.regular.tint(.black.opacity(0.35)).interactive(), in: Capsule())
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                Spacer(minLength: 0)

                if let channel = slots[index] {
                    Button {
                        dismiss()
                        onOpenSingle(channel)
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(6)
                            .glassSurface(.regular.tint(.black.opacity(0.35)).interactive(), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help(L10n.text("Open in Full Player"))
                }
            }
            .padding(10)
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isFocused ? Brand.accent : Color.white.opacity(0.14), lineWidth: isFocused ? 2.5 : 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture {
            selectAudio(slot: index)
        }
    }

    private func assign(_ channel: Channel, to index: Int) {
        clearSlot(index)
        slots[index] = channel
        let options: [String: Any] = channel.headers.isEmpty ? [:] : ["AVURLAssetHTTPHeaderFieldsKey": channel.headers]
        let asset = AVURLAsset(url: channel.url, options: options)
        let player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
        player.isMuted = (index != activeAudioSlot)
        player.play()
        players[index] = player
    }

    private func clearSlot(_ index: Int) {
        players[index]?.pause()
        players[index]?.replaceCurrentItem(with: nil)
        players[index] = nil
        slots[index] = nil
    }

    private func selectAudio(slot: Int) {
        activeAudioSlot = slot
        for index in players.indices {
            players[index]?.isMuted = (index != slot)
        }
    }
}

/// Lightweight `AVPlayerView` wrapper without chrome for 2×2 multi-view cells.
private struct MultiViewPlayerSurface: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .none
        view.videoGravity = .resizeAspect
        view.player = player
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player { view.player = player }
    }
}

/// Local live stream recorder writing HTTP/HTTPS stream bytes safely to `~/Movies/Yingxia Recordings/`.
@MainActor @Observable final class LiveStreamRecorder {
    /// Allowed URL schemes for live stream recording to prevent local file disclosure.
    private static let allowedSchemes: Set<String> = ["http", "https"]
    /// Maximum sanitized channel stem length for output filenames.
    private static let maxNameLength = 48
    /// Write buffer size (64 KiB) before flushing chunks to disk.
    private static let flushThresholdBytes = 65_536
    /// Bytes per megabyte used for live recording size readout.
    private static let bytesPerMegabyte: Double = 1_048_576

    private(set) var isRecording = false
    private(set) var bytesWritten: Int64 = 0
    private(set) var startedAt: Date?
    private(set) var lastNotice: String?
    @ObservationIgnored private var task: Task<Void, Never>?

    /// Concise live status string shown on the Record button while capturing.
    var statusText: String {
        let mb = Double(bytesWritten) / Self.bytesPerMegabyte
        return String(format: "REC %.1f MB", mb)
    }

    /// Starts recording `channel` into a sanitized `.ts` file inside `~/Movies/Yingxia Recordings`.
    func start(channel: Channel) {
        stop()
        guard let scheme = channel.url.scheme?.lowercased(), Self.allowedSchemes.contains(scheme) else {
            lastNotice = L10n.text("Only http and https streams can be recorded.")
            return
        }
        guard let outputURL = Self.makeOutputURL(channelName: channel.displayName) else {
            lastNotice = L10n.text("Unable to prepare recording directory.")
            return
        }
        isRecording = true
        bytesWritten = 0
        startedAt = Date()
        lastNotice = L10n.text("Recording to %@", outputURL.lastPathComponent)

        var request = URLRequest(url: channel.url)
        for (header, value) in channel.headers {
            request.setValue(value, forHTTPHeaderField: header)
        }
        let req = request
        task = Task { [weak self] in
            await self?.record(request: req, to: outputURL)
        }
    }

    /// Stops any active stream recording and flushes the file handle.
    func stop() {
        task?.cancel()
        task = nil
        if isRecording {
            isRecording = false
            startedAt = nil
        }
    }

    private func record(request: URLRequest, to fileURL: URL) async {
        do {
            FileManager.default.createFile(atPath: fileURL.path, contents: nil)
            let handle = try FileHandle(forWritingTo: fileURL)
            defer { try? handle.close() }

            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                lastNotice = L10n.text("Recording failed (HTTP %lld).", http.statusCode)
                isRecording = false
                return
            }

            var chunk = Data()
            for try await byte in bytes {
                if Task.isCancelled { break }
                chunk.append(byte)
                if chunk.count >= Self.flushThresholdBytes {
                    try handle.write(contentsOf: chunk)
                    let added = Int64(chunk.count)
                    chunk.removeAll(keepingCapacity: true)
                    bytesWritten += added
                }
            }
            if !chunk.isEmpty {
                try handle.write(contentsOf: chunk)
                bytesWritten += Int64(chunk.count)
            }
            lastNotice = L10n.text("Saved recording: %@", fileURL.lastPathComponent)
        } catch is CancellationError {
            lastNotice = L10n.text("Saved recording: %@", fileURL.lastPathComponent)
        } catch {
            lastNotice = L10n.text("Recording stopped: %@", error.localizedDescription)
        }
        isRecording = false
        startedAt = nil
    }

    /// Builds a path-traversal-safe `.ts` output path inside `~/Movies/Yingxia Recordings/` using thread-safe timestamp formatting.
    private static func makeOutputURL(channelName: String) -> URL? {
        guard let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first else {
            return nil
        }
        let dir = movies.appendingPathComponent("Yingxia Recordings", isDirectory: true).standardizedFileURL
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            return nil
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_ "))
        let cleaned = String(channelName.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let stem = String((cleaned.isEmpty ? "LiveStream" : cleaned).prefix(maxNameLength))
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: Date())
        let stamp = String(
            format: "%04d%02d%02d_%02d%02d%02d",
            parts.year ?? 0, parts.month ?? 0, parts.day ?? 0,
            parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0
        )
        let filename = "\(stem)_\(stamp).ts"
        let candidate = dir.appendingPathComponent(filename).standardizedFileURL
        guard candidate.deletingLastPathComponent() == dir else { return nil }
        return candidate
    }
}
#endif
