//
//  SearchResultReactor.swift
//  KaraokeBooks
//
//  Created by 안정흠 on 12/17/24.
//

import Foundation
import ReactorKit

final class SearchResultReactor: Reactor {
    var initialState = State()
    private let service: KaraokeSongSearching

    init(service: KaraokeSongSearching = AppEnvironment.makeKaraokeSearchService()) {
        self.service = service
    }
    enum Action {
        case searchQuery(String?)
        case songDetail(Song)
        case brandType(BrandType)
        case searchType(SearchScopeType)
        case currentRow(IndexPath)
        case search(String?)
        case clear
    }
    enum Mutation {
        case changeBrand(BrandType)
        case changeSearchType(SearchType)
        case changeQuery(String?)
        case songDetail(Song?)
        case startSearch(UUID, String)
        case searchSongs(UUID, [Song], reload: Bool)
        case searchFailed(UUID, String)
        case clear
    }
    struct State {
        var songs: [Song] = []
        var selectedSong: Song?
        var errorDescription: String?
        var isEmpty: Bool = true
        var hasCompletedSearch: Bool = false
        var isLoading: Bool = false
        
        var searchQuery: String?
        var brandType: BrandType = .tj
        var searchType: SearchType = .title
        var currentPage: Int = 0
        var currentRow: Int = 0
        // Only the latest submitted search may change results, errors or loading state.
        var searchRequestID: UUID?
    }
    
    func mutate(action: Action) -> Observable<Mutation> {
        switch action {
        case let .search(query):
            guard let query, !query.isEmpty else { return .just(.clear) }
            let requestID = UUID()
            return .concat(
                .just(.startSearch(requestID, query)),
                searchSongsByQuery(brand: currentState.brandType, type: currentState.searchType,
                                   query: query, requestID: requestID, reload: true)
            )
        case let .currentRow(indexPath):
            guard let query = currentState.searchQuery,
                  let requestID = currentState.searchRequestID,
                  !currentState.isLoading,
                  indexPath.row > currentState.songs.count - 2 else { return .empty() }
            return searchSongsByQuery(brand: currentState.brandType, type: currentState.searchType,
                                      query: query, requestID: requestID, reload: false)
        case let .brandType(brand):
            return .just(.changeBrand(brand))
        case let .searchType(type):
            switch type {
            case .title: return .just(.changeSearchType(.title))
            case .singer: return .just(.changeSearchType(.singer))
            }
        case let .songDetail(song):
            return .concat([.just(.songDetail(song)), .just(.songDetail(nil))])
        case .clear:
            return .just(.clear)
        case let .searchQuery(query):
            return .just(.changeQuery(query))
        }
    }
    func reduce(state: State, mutation: Mutation) -> State {
        var state = state
        switch mutation {
        case let .startSearch(requestID, query):
            state.searchRequestID = requestID
            state.searchQuery = query
            state.currentPage = 0
            state.isLoading = true
            state.hasCompletedSearch = false
            state.errorDescription = nil
            state.songs = []
            state.isEmpty = true
        case let .changeQuery(query):
            state.searchQuery = query
            state.currentPage = 0
            if query == nil { resetSearchResults(&state) }
        case let .changeBrand(brand):
            state.brandType = brand
            resetSearchResults(&state)
        case let .changeSearchType(type):
            state.searchType = type
            resetSearchResults(&state)
        case let .songDetail(song):
            state.selectedSong = song
        case let .searchSongs(requestID, songs, reload):
            guard state.searchRequestID == requestID else { return state }
            if reload { state.songs = songs }
            else { state.songs += songs }
            state.isLoading = false
            state.isEmpty = state.songs.isEmpty
            state.hasCompletedSearch = true
            state.currentPage += 1
            state.errorDescription = nil
        case .clear:
            state.searchQuery = nil
            resetSearchResults(&state)
        case let .searchFailed(requestID, message):
            guard state.searchRequestID == requestID else { return state }
            state.isLoading = false
            state.errorDescription = message
        }
        return state
    }
    func reactorForSetting(song: Song) -> SongDetailReactor? {
        return SongDetailReactor(song: song)
    }
    
    private func resetSearchResults(_ state: inout State) {
        state.searchRequestID = nil
        state.songs = []
        state.isEmpty = true
        state.hasCompletedSearch = false
        state.isLoading = false
        state.errorDescription = nil
        state.currentPage = 0
    }

    private func searchSongsByQuery(brand: BrandType,
                                    type: SearchType,
                                    query: String,
                                    requestID: UUID,
                                    reload: Bool
    ) -> Observable<Mutation> {
        service.searchSongsRequest(brand: brand, query: query, searchType: type)
            .asObservable()
            .map { .searchSongs(requestID, $0, reload: reload) }
            .catch { .just(.searchFailed(requestID, $0.localizedDescription)) }
    }
}
