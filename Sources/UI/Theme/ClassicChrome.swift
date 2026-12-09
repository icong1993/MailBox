import UIKit

/// 全局加固经典 iOS 18 实色导航栏与工具栏外观，彻底杜绝玻璃悬浮感
enum ClassicChrome {
    @MainActor
    static func apply() {
        let surface = UIColor { tc in
            tc.userInterfaceStyle == .dark
                ? UIColor(red: 0.082, green: 0.094, blue: 0.125, alpha: 1)
                : UIColor.white
        }
        let canvas = UIColor { tc in
            tc.userInterfaceStyle == .dark
                ? UIColor(red: 0.047, green: 0.055, blue: 0.071, alpha: 1)
                : UIColor(red: 0.949, green: 0.957, blue: 0.969, alpha: 1)
        }
        let divider = UIColor { tc in
            tc.userInterfaceStyle == .dark
                ? UIColor(red: 0.165, green: 0.192, blue: 0.247, alpha: 1)
                : UIColor(red: 0.863, green: 0.882, blue: 0.918, alpha: 1)
        }

        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithOpaqueBackground()
        navAppearance.backgroundColor = surface
        navAppearance.shadowColor = divider

        let scrollEdgeAppearance = UINavigationBarAppearance()
        scrollEdgeAppearance.configureWithOpaqueBackground()
        scrollEdgeAppearance.backgroundColor = canvas
        scrollEdgeAppearance.shadowColor = .clear

        let navBar = UINavigationBar.appearance()
        navBar.standardAppearance = navAppearance
        navBar.compactAppearance = navAppearance
        navBar.scrollEdgeAppearance = scrollEdgeAppearance

        let toolbarAppearance = UIToolbarAppearance()
        toolbarAppearance.configureWithOpaqueBackground()
        toolbarAppearance.backgroundColor = surface
        toolbarAppearance.shadowColor = divider
        UIToolbar.appearance().standardAppearance = toolbarAppearance
        UIToolbar.appearance().compactAppearance = toolbarAppearance
        UIToolbar.appearance().scrollEdgeAppearance = toolbarAppearance
    }
}
