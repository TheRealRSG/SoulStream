import AppIntents
import Foundation

struct SoulStreamMusicEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Music"
    static let defaultQuery = SoulStreamMusicQuery()
    let id: String
    @Property(title: "Title") var title: String
    @Property(title: "Artist") var artist: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(artist)", image: .init(systemName: symbol))
    }

    private var symbol: String {
        switch MusicIntentID(rawValue: id)?.kind {
        case .album: "square.stack"
        case .artist: "music.mic"
        case .playlist: "music.note.list"
        default: "music.note"
        }
    }

    init(record: MusicIntentRecord) {
        id = record.id
        title = record.title
        artist = record.subtitle
    }
}

struct SoulStreamMusicQuery: EntityStringQuery {
    @Dependency private var runtime: SoulStreamRuntime

    @MainActor
    func entities(for identifiers: [String]) async throws -> [SoulStreamMusicEntity] {
        let service = MusicIntentService(container: try await runtime.container())
        return try await service.resolve(identifiers).map(SoulStreamMusicEntity.init)
    }

    @MainActor
    func entities(matching string: String) async throws -> [SoulStreamMusicEntity] {
        let service = MusicIntentService(container: try await runtime.container())
        return try await service.search(string).map(SoulStreamMusicEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [SoulStreamMusicEntity] {
        let service = MusicIntentService(container: try await runtime.container())
        return try await service.suggestions().map(SoulStreamMusicEntity.init)
    }
}

nonisolated extension Mood: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Mood"
    static let caseDisplayRepresentations: [Mood: DisplayRepresentation] = [
        .night: "Night", .energetic: "Energetic", .workout: "Workout", .chill: "Chill", .focus: "Focus"
    ]
}
