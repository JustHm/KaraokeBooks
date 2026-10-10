//
//  FavoriteMemoAndRouletteTests.swift
//  KaraokeBooks
//
//  Created by 안정흠 on 2026/08/31.
//

import XCTest
import CoreData
import RxSwift
@testable import KaraokeBooks

final class FavoriteMemoAndRouletteTests: XCTestCase {
    func testRouletteDrawsEachUniqueSongBeforeStartingAnotherCycle() {
        let songs = (0..<4).map { song(number: String($0)) }
        let reactor = FavoriteRouletteReactor(songs: songs + [songs[0]])
        var state = reactor.initialState
        var drawn = Set<String>()
        for _ in songs {
            state = reactor.reduce(state: state, mutation: .draw)
            XCTAssertTrue(drawn.insert(state.song!.id).inserted)
        }
        XCTAssertEqual(drawn, Set(songs.map(\.id)))
        XCTAssertTrue(state.remaining.isEmpty)
        state = reactor.reduce(state: state, mutation: .draw)
        XCTAssertEqual(state.remaining.count, 3)
    }

    func testRouletteRefreshesMemoAndRemovesDeletedFavorites() {
        var first = song(number: "1")
        let second = song(number: "2")
        let reactor = FavoriteRouletteReactor(songs: [first, second])
        var state = reactor.initialState
        state.song = first
        state.remaining = [second]
        first.memo = "키 -2"
        state = reactor.reduce(state: state, mutation: .refresh([first, second]))
        XCTAssertEqual(state.song?.memo, "키 -2")
        XCTAssertEqual(state.remaining.map(\.id), [second.id])
        state = reactor.reduce(state: state, mutation: .refresh([second]))
        XCTAssertNil(state.song)
        state = reactor.reduce(state: state, mutation: .draw)
        XCTAssertEqual(state.song?.id, second.id)
        state = reactor.reduce(state: state, mutation: .refresh([]))
        state = reactor.reduce(state: state, mutation: .draw)
        XCTAssertNil(state.song)
        XCTAssertTrue(state.remaining.isEmpty)
    }

    func testOldStoreMigratesAndMemoPersistsWithoutMergingDuplicates() throws {
        let modelDirectory = try XCTUnwrap(Bundle(for: PersistenceManager.self).url(forResource: "SongModel", withExtension: "momd"))
        let oldModel = try XCTUnwrap(NSManagedObjectModel(contentsOf: modelDirectory.appendingPathComponent("SongModel.mom")))
        let newModel = try XCTUnwrap(NSManagedObjectModel(contentsOf: modelDirectory.appendingPathComponent("SongModel-v2.mom")))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("favorites.sqlite")
        let favorite = song(number: "14515")
        let old = try container(model: oldModel, url: url)
        for _ in 0..<2 {
            let record = NSEntityDescription.insertNewObject(forEntityName: "FavoriteSong", into: old.viewContext)
            for (key, value) in ["id": favorite.id, "brand": favorite.brand.name, "number": favorite.no,
                                 "title": favorite.title, "singer": favorite.singer,
                                 "composer": favorite.composer, "lyricist": favorite.lyricist] {
                record.setValue(value, forKey: key)
            }
        }
        try old.viewContext.save()
        try close(old)
        let migrated = try container(model: newModel, url: url)
        let persistence = PersistenceManager(container: migrated)
        XCTAssertNil(try persistence.memo(songID: favorite.id))
        XCTAssertEqual(try persistence.fetchByBrand(brand: favorite.brand.name).count, 2)
        try persistence.saveMemo("  키 -2\n후렴은 천천히  ", songID: favorite.id)
        XCTAssertTrue(try persistence.fetchByBrand(brand: favorite.brand.name).allSatisfy { $0.memo == "키 -2\n후렴은 천천히" })
        try close(migrated)
        let reopened = try container(model: newModel, url: url)
        let restored = PersistenceManager(container: reopened)
        XCTAssertEqual(try restored.memo(songID: favorite.id), "키 -2\n후렴은 천천히")
        try restored.saveMemo(" \n ", songID: favorite.id)
        XCTAssertNil(try restored.memo(songID: favorite.id))
        try restored.saveMemo("삭제할 메모", songID: favorite.id)
        try restored.deleteSongs(ids: [favorite.id])
        XCTAssertNil(try restored.memo(songID: favorite.id))
        XCTAssertThrowsError(try restored.saveMemo("없는 곡", songID: favorite.id))
        try close(reopened)
    }

    func testLegacyImportDoesNotRestoreDeletedSongAfterStoreReopens() throws {
        let defaults = isolatedDefaults()
        let manager = UserDefaultsManager()
        let first = song(number: "1")
        let second = Song(brand: .kumyoung, no: "2", title: "KY", singer: "가수",
                          composer: "작곡", lyricist: "작사", release: "")
        let tjData = try PropertyListEncoder().encode([first])
        let kyData = try PropertyListEncoder().encode([second])
        defaults.set(tjData, forKey: UserDefaultsManager.Key.tjFavorite.rawValue)
        defaults.set(kyData, forKey: UserDefaultsManager.Key.kyFavorite.rawValue)
        let model = try currentModel()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("favorites.sqlite")
        let store = try container(model: model, url: url)
        let persistence = PersistenceManager(container: store)
        try persistence.addFavoriteSong(song: first)
        try persistence.saveMemo("기존 메모", songID: first.id)
        try manager.migrateFavoritesIfNeeded(to: persistence, defaults: defaults)
        XCTAssertEqual(try persistence.fetchByBrand(brand: "TJ").count, 1)
        XCTAssertEqual(try persistence.memo(songID: first.id), "기존 메모")
        XCTAssertTrue(defaults.bool(forKey: UserDefaultsManager.Key.favoriteMigrationCompleted.rawValue))
        try persistence.deleteSong(id: first.id)
        try close(store)
        let reopened = try container(model: model, url: url)
        let restored = PersistenceManager(container: reopened)
        try manager.migrateFavoritesIfNeeded(to: restored, defaults: defaults)
        XCTAssertFalse(try restored.isExist(songID: first.id))
        XCTAssertTrue(try restored.isExist(songID: second.id))
        XCTAssertEqual(defaults.data(forKey: UserDefaultsManager.Key.tjFavorite.rawValue), tjData)
        XCTAssertEqual(defaults.data(forKey: UserDefaultsManager.Key.kyFavorite.rawValue), kyData)
        try close(reopened)
    }

    func testCorruptLegacyDataDoesNotMarkImportCompleteAndCanRetry() throws {
        let defaults = isolatedDefaults()
        let persistence = try memoryPersistence()
        let first = song(number: "1")
        defaults.set(try PropertyListEncoder().encode([first]), forKey: UserDefaultsManager.Key.tjFavorite.rawValue)
        defaults.set(Data("invalid".utf8), forKey: UserDefaultsManager.Key.kyFavorite.rawValue)
        XCTAssertThrowsError(try UserDefaultsManager().migrateFavoritesIfNeeded(to: persistence, defaults: defaults))
        XCTAssertFalse(defaults.bool(forKey: UserDefaultsManager.Key.favoriteMigrationCompleted.rawValue))
        XCTAssertFalse(try persistence.isExist(songID: first.id))
        defaults.set(try PropertyListEncoder().encode([Song]()), forKey: UserDefaultsManager.Key.kyFavorite.rawValue)
        try UserDefaultsManager().migrateFavoritesIfNeeded(to: persistence, defaults: defaults)
        XCTAssertTrue(try persistence.isExist(songID: first.id))
        XCTAssertTrue(defaults.bool(forKey: UserDefaultsManager.Key.favoriteMigrationCompleted.rawValue))
    }

    func testPartialLegacyImportRetriesFailedSaveWithoutDuplicatingSavedSongs() throws {
        let defaults = isolatedDefaults()
        let store = FailingSaveContainer(name: "SongModel", managedObjectModel: try currentModel())
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        description.shouldAddStoreAsynchronously = false
        store.persistentStoreDescriptions = [description]
        var failure: Error?
        store.loadPersistentStores { _, error in failure = error }
        if let failure { throw failure }
        store.controlledContext.persistentStoreCoordinator = store.persistentStoreCoordinator
        store.controlledContext.failOnSave = 2
        let persistence = PersistenceManager(container: store)
        let songs = [song(number: "1"), song(number: "2")]
        defaults.set(try PropertyListEncoder().encode(songs), forKey: UserDefaultsManager.Key.tjFavorite.rawValue)
        XCTAssertThrowsError(try UserDefaultsManager().migrateFavoritesIfNeeded(to: persistence, defaults: defaults))
        XCTAssertFalse(defaults.bool(forKey: UserDefaultsManager.Key.favoriteMigrationCompleted.rawValue))
        XCTAssertTrue(try persistence.isExist(songID: songs[0].id))
        XCTAssertFalse(try persistence.isExist(songID: songs[1].id))
        store.controlledContext.failOnSave = nil
        try UserDefaultsManager().migrateFavoritesIfNeeded(to: persistence, defaults: defaults)
        XCTAssertTrue(defaults.bool(forKey: UserDefaultsManager.Key.favoriteMigrationCompleted.rawValue))
        XCTAssertEqual(try persistence.fetchByBrand(brand: "TJ").count, 2)
    }

    func testSingleDeleteRemovesEveryDuplicateAndItsMemoOnlyForRequestedSong() throws {
        let persistence = try memoryPersistence()
        let first = song(number: "1")
        let other = song(number: "2")
        let otherBrand = Song(brand: .dam, no: "1", title: "DAM", singer: "가수",
                              composer: "작곡", lyricist: "작사", release: "")
        for _ in 0..<2 {
            let record = NSEntityDescription.insertNewObject(forEntityName: "FavoriteSong", into: persistence.context)
            for (key, value) in ["id": first.id, "brand": "TJ", "number": first.no,
                                 "title": first.title, "singer": first.singer,
                                 "composer": first.composer, "lyricist": first.lyricist, "memo": "중복 메모"] {
                record.setValue(value, forKey: key)
            }
        }
        try persistence.context.save()
        try persistence.addFavoriteSong(song: other)
        try persistence.addFavoriteSong(song: otherBrand)
        XCTAssertEqual(try persistence.fetchByBrand(brand: "TJ").count, 3)
        XCTAssertTrue(try persistence.deleteSong(id: first.id))
        XCTAssertFalse(try persistence.isExist(songID: first.id))
        XCTAssertNil(try persistence.memo(songID: first.id))
        XCTAssertEqual(try persistence.fetchByBrand(brand: "TJ").count, 1)
        XCTAssertTrue(try persistence.isExist(songID: otherBrand.id))
        XCTAssertFalse(try persistence.deleteSong(id: first.id))
    }

    func testRepeatedFavoriteAddKeepsSingleRecordAndExistingMemo() throws {
        let persistence = try memoryPersistence()
        let favorite = song(number: "1")
        try persistence.addFavoriteSong(song: favorite)
        try persistence.saveMemo("메모 유지", songID: favorite.id)
        try persistence.addFavoriteSong(song: favorite)
        XCTAssertEqual(try persistence.fetchByBrand(brand: "TJ").count, 1)
        XCTAssertEqual(try persistence.memo(songID: favorite.id), "메모 유지")
    }

    func testFailedSingleDeleteRestoresSongAndMemoBeforeLaterSave() throws {
        let store = try failingSaveContainer()
        let persistence = PersistenceManager(container: store)
        let first = song(number: "1")
        try persistence.addFavoriteSong(song: first)
        try persistence.saveMemo("원래 메모", songID: first.id)
        let bag = DisposeBag()
        var deletionEvents: [Bool] = []
        persistence.event.subscribe(onNext: {
            if case let .deleted(success) = $0 { deletionEvents.append(success) }
        }).disposed(by: bag)
        store.controlledContext.failOnSave = 3
        XCTAssertThrowsError(try persistence.deleteSong(id: first.id))
        XCTAssertEqual(deletionEvents, [false])
        XCTAssertTrue(try persistence.isExist(songID: first.id))
        XCTAssertEqual(try persistence.memo(songID: first.id), "원래 메모")
        XCTAssertTrue(persistence.context.deletedObjects.isEmpty)
        XCTAssertFalse(persistence.context.hasChanges)

        let second = song(number: "2")
        try persistence.addFavoriteSong(song: second)
        let persistedContext = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        persistedContext.persistentStoreCoordinator = store.persistentStoreCoordinator
        let request = NSFetchRequest<NSManagedObject>(entityName: "FavoriteSong")
        request.predicate = NSPredicate(format: "id == %@", first.id)
        let records = try persistedContext.fetch(request)
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records.first?.value(forKey: "memo") as? String, "원래 메모")
        XCTAssertTrue(try persistence.deleteSong(id: first.id))
        XCTAssertFalse(try persistence.isExist(songID: first.id))
        XCTAssertNil(try persistence.memo(songID: first.id))
        XCTAssertTrue(try persistence.isExist(songID: second.id))
    }

    func testFailedBatchDeleteRestoresEverySongAndLaterMemoSaveKeepsThem() throws {
        let store = try failingSaveContainer()
        let persistence = PersistenceManager(container: store)
        let songs = [song(number: "1"), song(number: "2"), song(number: "3")]
        for song in songs { try persistence.addFavoriteSong(song: song) }
        store.controlledContext.failOnSave = 4
        XCTAssertThrowsError(try persistence.deleteSongs(ids: [songs[0].id, songs[1].id]))
        XCTAssertEqual(try persistence.fetchByBrand(brand: "TJ").count, 3)
        XCTAssertFalse(persistence.context.hasChanges)
        try persistence.saveMemo("다른 곡 메모", songID: songs[2].id)
        XCTAssertTrue(try persistence.isExist(songID: songs[0].id))
        XCTAssertTrue(try persistence.isExist(songID: songs[1].id))
        XCTAssertTrue(try persistence.deleteSongs(ids: [songs[0].id, songs[1].id]))
        XCTAssertEqual(try persistence.fetchByBrand(brand: "TJ").map { $0.id }, [songs[2].id])
        XCTAssertEqual(try persistence.memo(songID: songs[2].id), "다른 곡 메모")
    }

    func testDetailKeepsFavoriteAndMemoAfterFailedRemovalAndCanRetry() throws {
        let store = try failingSaveContainer()
        let persistence = PersistenceManager(container: store)
        let favorite = song(number: "1")
        try persistence.addFavoriteSong(song: favorite)
        try persistence.saveMemo("기존 메모", songID: favorite.id)
        let reactor = SongDetailReactor(song: favorite, persistence: persistence)
        let bag = DisposeBag()
        reactor.state.subscribe().disposed(by: bag)
        reactor.action.onNext(.viewDidLoad)
        store.controlledContext.failOnSave = 3
        reactor.action.onNext(.starTapped)
        XCTAssertTrue(reactor.currentState.isStar)
        XCTAssertEqual(reactor.currentState.memo, "기존 메모")
        XCTAssertNotNil(reactor.currentState.errorMessage)
        reactor.action.onNext(.saveMemo("수정한 메모"))
        XCTAssertEqual(try persistence.memo(songID: favorite.id), "수정한 메모")
        reactor.action.onNext(.starTapped)
        XCTAssertFalse(reactor.currentState.isStar)
        XCTAssertNil(reactor.currentState.memo)
        XCTAssertFalse(try persistence.isExist(songID: favorite.id))
    }

    private func failingSaveContainer() throws -> FailingSaveContainer {
        let store = FailingSaveContainer(name: "SongModel", managedObjectModel: try currentModel())
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        description.shouldAddStoreAsynchronously = false
        store.persistentStoreDescriptions = [description]
        var failure: Error?
        store.loadPersistentStores { _, error in failure = error }
        if let failure { throw failure }
        store.controlledContext.persistentStoreCoordinator = store.persistentStoreCoordinator
        return store
    }

    private func isolatedDefaults() -> UserDefaults {
        let name = "KaraokeBooksTests.legacyImport." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    private func currentModel() throws -> NSManagedObjectModel {
        let url = try XCTUnwrap(Bundle(for: PersistenceManager.self).url(forResource: "SongModel", withExtension: "momd"))
        return try XCTUnwrap(NSManagedObjectModel(contentsOf: url))
    }

    private func memoryPersistence() throws -> PersistenceManager {
        let store = NSPersistentContainer(name: "SongModel", managedObjectModel: try currentModel())
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        description.shouldAddStoreAsynchronously = false
        store.persistentStoreDescriptions = [description]
        var failure: Error?
        store.loadPersistentStores { _, error in failure = error }
        if let failure { throw failure }
        return PersistenceManager(container: store)
    }

    private func container(model: NSManagedObjectModel, url: URL) throws -> NSPersistentContainer {
        let container = NSPersistentContainer(name: "SongModel", managedObjectModel: model)
        let description = NSPersistentStoreDescription(url: url)
        description.shouldAddStoreAsynchronously = false
        description.shouldMigrateStoreAutomatically = true
        description.shouldInferMappingModelAutomatically = true
        container.persistentStoreDescriptions = [description]
        var failure: Error?
        container.loadPersistentStores { _, error in failure = error }
        if let failure { throw failure }
        return container
    }

    private func close(_ container: NSPersistentContainer) throws {
        container.viewContext.reset()
        for store in container.persistentStoreCoordinator.persistentStores {
            try container.persistentStoreCoordinator.remove(store)
        }
    }

    private func song(number: String) -> Song {
        Song(brand: .tj, no: number, title: "테스트 곡", singer: "가수", composer: "작곡", lyricist: "작사", release: "")
    }
}

private final class FailingSaveContainer: NSPersistentContainer {
    let controlledContext = FailingSaveContext(concurrencyType: .mainQueueConcurrencyType)
    override var viewContext: NSManagedObjectContext { controlledContext }
}

private final class FailingSaveContext: NSManagedObjectContext {
    var failOnSave: Int?
    private var saveCount = 0

    override func save() throws {
        saveCount += 1
        if saveCount == failOnSave {
            throw NSError(domain: "KaraokeBooksTests", code: 1)
        }
        try super.save()
    }
}
