//
//  SongListDisplayItemTests.swift
//  KaraokeBooksTests
//
//  Created by 안정흠 on 2026/08/31.
//

import XCTest
import UIKit
@testable import KaraokeBooks

final class SongListDisplayItemTests: XCTestCase {
    func testDoesNotInsertNativeAdWhenThereAreNoSongs() {
        let items = makeSongs(count: 0).displayItems(nativeAdCount: 1)

        XCTAssertEqual(items.count, 0)
        XCTAssertFalse(items.contains { item in
            if case .nativeAd = item { return true }
            return false
        })
    }

    func testInsertsNativeAdAfterFirstSongWhenThereIsOneSong() {
        let songs = makeSongs(count: 1)
        let items = songs.displayItems(nativeAdCount: 1)

        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[1], .nativeAd(slot: 0))
    }

    func testInsertsNativeAdAfterSecondSongWhenThereAreTwoToFourSongs() {
        let songs = makeSongs(count: 4)
        let items = songs.displayItems(nativeAdCount: 1)

        XCTAssertEqual(items.count, 5)
        XCTAssertEqual(items[2], .nativeAd(slot: 0))
        XCTAssertEqual(items[3].song, songs[2])
    }

    func testInsertsNativeAdAfterFifthSongWhenThereAreAtLeastFiveSongs() {
        let songs = makeSongs(count: 6)
        let items = songs.displayItems(nativeAdCount: 1)

        XCTAssertEqual(items.count, 7)
        XCTAssertEqual(items[5], .nativeAd(slot: 0))
        XCTAssertEqual(items[6].song, songs[5])
    }

    func testSongIdentityIsPreservedAfterNativeAdInsertion() {
        let songs = makeSongs(count: 10)
        let items = songs.displayItems(nativeAdCount: 1)

        XCTAssertEqual(items[4].song, songs[4])
        XCTAssertNil(items[5].song)
        XCTAssertEqual(items[6].song, songs[5])
        XCTAssertEqual(items[6].rank, 5)
    }

    func testDoesNotInsertNativeAdWhenItIsUnavailable() {
        let songs = makeSongs(count: 10)
        let items = songs.displayItems(nativeAdCount: 0)

        XCTAssertEqual(items.count, songs.count)
        XCTAssertEqual(items.compactMap(\.song), songs)
    }

    func testInsertsNativeAdAfterFifthSongAndEveryTwentiethSongThereafter() {
        let songs = makeSongs(count: 50)
        let items = songs.displayItems(nativeAdCount: songs.nativeAdSlotCount)

        XCTAssertEqual(items[5], .nativeAd(slot: 0))
        XCTAssertEqual(items[26], .nativeAd(slot: 1))
        XCTAssertEqual(items[47], .nativeAd(slot: 2))
        XCTAssertEqual(songs.nativeAdSlotCount, 3)
        XCTAssertEqual(items.count, 53)
        XCTAssertEqual(items.compactMap(\.song), songs)
    }

    func testPageRestoresSelectionBySongIDAfterRowsMove() throws {
        let songs = makeSongs(count: 3)
        let (page, table) = try makePage(songs: Array(songs.prefix(2)))
        select(row: 1, page: page, table: table)
        page.render(SongListPageState(songs: [songs[2], songs[0], songs[1]], hasLoaded: true))
        table.layoutIfNeeded()
        XCTAssertEqual(table.indexPathsForSelectedRows, [IndexPath(row: 2, section: 0)])
        XCTAssertEqual(page.selectedSongs.map(\.id), [songs[1].id])
        page.tableView(table, didDeselectRowAt: IndexPath(row: 2, section: 0))
        XCTAssertTrue(page.selectedSongs.isEmpty)
    }

    func testPageDropsRemovedSelectionAndNotifiesOwner() throws {
        let songs = makeSongs(count: 2)
        let (page, table) = try makePage(songs: songs)
        select(row: 1, page: page, table: table)
        var reportedSongs: [Song]?
        page.onSelectionChanged = { reportedSongs = page.selectedSongs }
        defer { page.onSelectionChanged = nil }
        page.render(SongListPageState(songs: [songs[0]], hasLoaded: true))
        table.layoutIfNeeded()
        XCTAssertTrue((table.indexPathsForSelectedRows ?? []).isEmpty)
        XCTAssertTrue(page.selectedSongs.isEmpty)
        XCTAssertEqual(reportedSongs, [])
        XCTAssertNil(page.tableView(table, willSelectRowAt: IndexPath(row: 1, section: 0)))
        page.tableView(table, didSelectRowAt: IndexPath(row: 1, section: 0))
        page.tableView(table, didDeselectRowAt: IndexPath(row: 1, section: 0))
        XCTAssertTrue(page.selectedSongs.isEmpty)
    }

    func testPageKeepsSelectionAndUpdatedMemoAfterReload() throws {
        var songs = makeSongs(count: 2)
        let (page, table) = try makePage(songs: songs)
        select(row: 1, page: page, table: table)
        songs[1].memo = "수정한 메모"
        page.render(SongListPageState(songs: songs, hasLoaded: true))
        table.layoutIfNeeded()
        XCTAssertEqual(table.indexPathsForSelectedRows, [IndexPath(row: 1, section: 0)])
        XCTAssertEqual(page.selectedSongs, [songs[1]])
        page.setTableEditing(false, animated: false)
        page.clearSelection()
        XCTAssertTrue(page.selectedSongs.isEmpty)
        XCTAssertTrue((table.indexPathsForSelectedRows ?? []).isEmpty)
    }

    private func makePage(songs: [Song]) throws -> (BrandSongPageViewController, UITableView) {
        let page = BrandSongPageViewController(brand: .tj, emptyMessage: nil)
        page.loadViewIfNeeded()
        page.view.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        page.render(SongListPageState(songs: songs, hasLoaded: true))
        page.view.layoutIfNeeded()
        let table = try XCTUnwrap(page.view.subviews.compactMap { $0 as? UITableView }.first)
        page.setTableEditing(true, animated: false)
        return (page, table)
    }

    private func select(row: Int, page: BrandSongPageViewController, table: UITableView) {
        let index = IndexPath(row: row, section: 0)
        table.selectRow(at: index, animated: false, scrollPosition: .none)
        page.tableView(table, didSelectRowAt: index)
    }

    private func makeSongs(count: Int) -> [Song] {
        (0..<count).map { index in
            Song(
                brand: .tj,
                no: "\(index)",
                title: "노래 \(index)",
                singer: "가수 \(index)",
                composer: "작곡가",
                lyricist: "작사가",
                release: "2026"
            )
        }
    }
}
