import UIKit

/// 全局加固经典 iOS 18 实色导航栏与工具栏外观，彻底杜绝玻璃悬浮感
enum ClassicChrome {
    @MainActor
    static func apply() {
        let surface = MailTheme.surfaceUIColor
        let canvas = MailTheme.canvasUIColor
        let divider = MailTheme.dividerUIColor
        let ink = MailTheme.inkUIColor
        let accent = MailTheme.accentUIColor

        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithOpaqueBackground()
        navAppearance.backgroundColor = surface
        navAppearance.shadowColor = divider
        navAppearance.titleTextAttributes = [.foregroundColor: ink]
        navAppearance.largeTitleTextAttributes = [.foregroundColor: ink]

        let scrollEdgeAppearance = UINavigationBarAppearance()
        scrollEdgeAppearance.configureWithOpaqueBackground()
        scrollEdgeAppearance.backgroundColor = canvas
        scrollEdgeAppearance.shadowColor = .clear
        scrollEdgeAppearance.titleTextAttributes = [.foregroundColor: ink]
        scrollEdgeAppearance.largeTitleTextAttributes = [.foregroundColor: ink]

        let navBar = UINavigationBar.appearance()
        navBar.standardAppearance = navAppearance
        navBar.compactAppearance = navAppearance
        navBar.scrollEdgeAppearance = scrollEdgeAppearance
        navBar.tintColor = accent

        let toolbarAppearance = UIToolbarAppearance()
        toolbarAppearance.configureWithOpaqueBackground()
        toolbarAppearance.backgroundColor = surface
        toolbarAppearance.shadowColor = divider
        let toolbar = UIToolbar.appearance()
        toolbar.standardAppearance = toolbarAppearance
        toolbar.compactAppearance = toolbarAppearance
        toolbar.scrollEdgeAppearance = toolbarAppearance
        toolbar.tintColor = accent

        UISearchBar.appearance().tintColor = accent
        UITableView.appearance().separatorColor = divider
    }
}
