//
//  SceneDelegate.swift
//  KaraokeBooks
//
//  Created by 안정흠 on 2023/02/08.
//

import UIKit

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = (scene as? UIWindowScene) else { return }
        window = UIWindow(windowScene: windowScene)
        let reactor = HomeReactor()
        let vc = HomeViewController(reactor: reactor)
        window?.rootViewController = UINavigationController(rootViewController: vc)
        window?.backgroundColor = .customBackground
        window?.tintColor = .systemRed
        window?.makeKeyAndVisible()
        migrationToCoreData()
    }
    
    func migrationToCoreData() {
        do {
            try UserDefaultsManager().migrateFavoritesIfNeeded(to: .shared)
        } catch {
            print("Migration Error: \(error.localizedDescription)")
        }
    }
}
