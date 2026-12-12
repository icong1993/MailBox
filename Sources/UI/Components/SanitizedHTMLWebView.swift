import SafariServices
import SwiftUI
import WebKit

struct HTMLContentMetrics: Equatable, Sendable {
    let height: CGFloat
    let isWide: Bool
    let needsHScroll: Bool
    let viewportWidth: CGFloat
}

private final class MeasuringWKWebView: WKWebView {
    var onWidthChanged: ((CGFloat) -> Void)?
    private var lastReportedWidth: CGFloat = 0

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        if width >= 10 && abs(width - lastReportedWidth) > 1 {
            lastReportedWidth = width
            onWidthChanged?(width)
        }
    }
}

/// 安全的净化 HTML 正文渲染器：支持超宽商业邮件等比缩屏、原始比例横滑、浅色纸面切换与外链跳 Safari
struct SanitizedHTMLWebView: UIViewRepresentable {
    let html: String
    let isDarkMode: Bool
    var fitToWidth: Bool = true
    var forceLightPaper: Bool = false
    @Binding var dynamicHeight: CGFloat
    var onMetricsMeasured: ((HTMLContentMetrics) -> Void)? = nil

    struct ContentKey: Equatable {
        let html: String
        let isDark: Bool
    }

    private struct HTMLMetrics: Decodable {
        let height: CGFloat
        let isWide: Bool
        let needsHScroll: Bool
        let viewportWidth: CGFloat
        let hasPendingImages: Bool
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.dataDetectorTypes = [.link, .phoneNumber]

        let webView = MeasuringWKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.scrollView.alwaysBounceVertical = false
        webView.scrollView.alwaysBounceHorizontal = false
        webView.scrollView.showsVerticalScrollIndicator = false
        webView.scrollView.showsHorizontalScrollIndicator = false
        webView.scrollView.isDirectionalLockEnabled = true
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.backgroundColor = .clear

        let coordinator = context.coordinator
        webView.onWidthChanged = { [weak coordinator, weak webView] _ in
            guard let coordinator, let webView else { return }
            coordinator.handleViewportWidthChanged(in: webView)
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        let effectiveDark = isDarkMode && !forceLightPaper
        let contentKey = ContentKey(html: html, isDark: effectiveDark)

        if coordinator.lastContentKey != contentKey {
            coordinator.lastContentKey = contentKey
            coordinator.lastAppliedFitToWidth = fitToWidth
            coordinator.hasFinishedNavigation = false
            coordinator.loadGeneration += 1
            coordinator.hasReportedReadyForGeneration = 0
            let generation = coordinator.loadGeneration

            let wrapped = wrapHTML(html: html, isDark: effectiveDark)
            webView.loadHTMLString(wrapped, baseURL: nil)

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) { [weak coordinator, weak webView] in
                guard let coordinator, let webView else { return }
                guard coordinator.loadGeneration == generation,
                      coordinator.hasReportedReadyForGeneration != generation else { return }
                coordinator.measureOrFallback(in: webView, generation: generation)
            }
        } else if coordinator.lastAppliedFitToWidth != fitToWidth {
            coordinator.lastAppliedFitToWidth = fitToWidth
            if coordinator.hasFinishedNavigation {
                coordinator.measureAndApplyLayout(
                    in: webView,
                    generation: coordinator.loadGeneration,
                    remainingImageRechecks: 0
                )
            }
        }
    }

    private func wrapHTML(html: String, isDark: Bool) -> String {
        let fg = isDark ? "#F1F5FB" : "#101726"
        let muted = isDark ? "#94A3BC" : "#55627A"
        let link = isDark ? "#5CA3FF" : "#1B5AE0"
        let quoteBorder = isDark ? "#2E3B52" : "#CBD5E4"
        let codeBg = isDark ? "#1B2333" : "#EAEFF6"
        let tableBorder = isDark ? "#273247" : "#DCE3EE"
        return """
        <!doctype html>
        <html>
        <head>
        <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=3.0, user-scalable=yes">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src https: http: data: cid:; style-src 'unsafe-inline'; font-src data:;">
        <style>
          :root { color-scheme: \(isDark ? "dark" : "light"); }
          html, body {
            margin: 0;
            padding: 0;
            height: auto !important;
            min-height: 0 !important;
            background: transparent;
            color: \(fg);
            font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", "Helvetica Neue", sans-serif;
            font-size: 15.5px;
            line-height: 1.64;
            -webkit-text-size-adjust: 100%;
            overflow-x: visible;
            overflow-y: hidden;
          }
          #mb-viewport {
            position: relative;
            width: 100%;
            overflow: visible;
          }
          #mb-root {
            display: inline-block;
            min-width: 100%;
            padding-bottom: 8px;
            box-sizing: border-box;
            word-wrap: break-word;
            overflow-wrap: break-word;
          }
          img { max-width: 100%; height: auto; border-radius: 6px; }
          table { border-collapse: collapse; }
          td, th { border-color: \(tableBorder); }
          pre, code {
            font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
            font-size: 13px;
            background: \(codeBg);
            border-radius: 6px;
          }
          pre { padding: 10px 12px; overflow-x: auto; }
          code { padding: 1px 4px; }
          a { color: \(link); text-decoration: none; }
          blockquote {
            margin: 8px 0;
            padding: 4px 0 4px 12px;
            border-left: 2.5px solid \(quoteBorder);
            color: \(muted);
          }
          hr { border: 0; border-top: 1px solid \(quoteBorder); margin: 12px 0; }
        </style>
        </head>
        <body><div id="mb-viewport"><div id="mb-root">\(html)</div></div></body>
        </html>
        """
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: SanitizedHTMLWebView
        var lastContentKey: ContentKey?
        var lastAppliedFitToWidth: Bool = true
        var hasFinishedNavigation: Bool = false
        var loadGeneration: Int = 0
        var hasReportedReadyForGeneration: Int = 0

        init(_ parent: SanitizedHTMLWebView) {
            self.parent = parent
            self.lastAppliedFitToWidth = parent.fitToWidth
        }

        func handleViewportWidthChanged(in webView: WKWebView) {
            guard hasFinishedNavigation else { return }
            let isFirstMeasure = (hasReportedReadyForGeneration != loadGeneration)
            measureAndApplyLayout(
                in: webView,
                generation: loadGeneration,
                remainingImageRechecks: isFirstMeasure ? 2 : 0
            )
        }

        func measureOrFallback(in webView: WKWebView, generation: Int) {
            guard loadGeneration == generation, hasReportedReadyForGeneration != generation else { return }
            if hasFinishedNavigation && webView.bounds.width >= 10 {
                measureAndApplyLayout(in: webView, generation: generation, remainingImageRechecks: 0)
            } else {
                reportFallbackMetrics(in: webView, generation: generation)
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            hasFinishedNavigation = true
            let generation = loadGeneration
            guard webView.bounds.width >= 10 else {
                return
            }
            measureAndApplyLayout(in: webView, generation: generation, remainingImageRechecks: 2)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            reportFallbackMetrics(in: webView, generation: loadGeneration)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            reportFallbackMetrics(in: webView, generation: loadGeneration)
        }

        private func reportFallbackMetrics(in webView: WKWebView, generation: Int) {
            let vw = max(0, webView.bounds.width)
            let clamped = max(80, min(max(webView.scrollView.contentSize.height, parent.dynamicHeight), 16000))
            DispatchQueue.main.async { [weak self] in
                guard let self, self.loadGeneration == generation,
                      self.hasReportedReadyForGeneration != generation else { return }
                self.hasReportedReadyForGeneration = generation
                let metrics = HTMLContentMetrics(
                    height: clamped,
                    isWide: false,
                    needsHScroll: false,
                    viewportWidth: vw
                )
                var tx = Transaction()
                tx.disablesAnimations = true
                withTransaction(tx) {
                    if abs(self.parent.dynamicHeight - clamped) > 2 {
                        self.parent.dynamicHeight = clamped
                    }
                    self.parent.onMetricsMeasured?(metrics)
                }
            }
        }

        func measureAndApplyLayout(in webView: WKWebView, generation: Int, remainingImageRechecks: Int) {
            guard loadGeneration == generation else { return }
            let hostWidth = Int(round(webView.bounds.width))
            if hostWidth < 10 { return }

            let fitToWidthFlag = parent.fitToWidth ? "true" : "false"
            let js = """
            (function() {
              var root = document.getElementById('mb-root');
              var viewport = document.getElementById('mb-viewport');
              if (!root || !viewport) return null;

              root.style.transform = '';
              root.style.transformOrigin = '';
              root.style.width = '';
              viewport.style.width = '';
              viewport.style.height = '';
              viewport.style.overflow = '';
              document.body.style.height = '';

              var hostVW = \(hostWidth);
              var vw = hostVW > 0 ? hostVW : (document.documentElement.clientWidth || window.innerWidth || 0);
              var cw = Math.max(root.scrollWidth || 0, Math.ceil(root.getBoundingClientRect().width || 0));
              var isWide = (vw > 0 && cw > vw + 2);
              var scale = 1.0;
              var needsHScroll = false;
              var fitToWidth = \(fitToWidthFlag);

              if (fitToWidth && isWide) {
                scale = Math.max(0.48, vw / cw);
                root.style.width = cw + 'px';
                root.style.transformOrigin = 'top left';
                root.style.transform = 'scale(' + scale + ')';
                if (cw * scale > vw + 2) {
                  needsHScroll = true;
                }
              } else if (!fitToWidth && isWide) {
                needsHScroll = true;
              }

              var rawHeight = root.scrollHeight || 0;
              var visualHeight = Math.ceil(root.getBoundingClientRect().height || 0);
              var scaledHeight = Math.max(Math.ceil(rawHeight * scale), visualHeight);
              if (isWide) {
                var targetWidth = needsHScroll ? Math.ceil(cw * scale) : vw;
                viewport.style.width = targetWidth + 'px';
                viewport.style.overflow = 'hidden';
              }
              viewport.style.height = scaledHeight + 'px';
              document.body.style.height = scaledHeight + 'px';

              var hasPendingImages = false;
              var imgs = document.images;
              if (imgs && imgs.length) {
                for (var i = 0; i < imgs.length; i++) {
                  if (!imgs[i].complete) {
                    hasPendingImages = true;
                    break;
                  }
                }
              }

              return JSON.stringify({
                height: scaledHeight,
                isWide: isWide,
                needsHScroll: needsHScroll,
                viewportWidth: vw,
                hasPendingImages: hasPendingImages
              });
            })();
            """

            // 仅执行宿主测量脚本，不开启网页内任意 JavaScript
            webView.evaluateJavaScript(js) { [weak self, weak webView] result, _ in
                guard let self, let webView, self.loadGeneration == generation else { return }
                var metrics = HTMLMetrics(
                    height: max(webView.scrollView.contentSize.height, 80),
                    isWide: false,
                    needsHScroll: false,
                    viewportWidth: CGFloat(hostWidth),
                    hasPendingImages: false
                )
                if let jsonString = result as? String,
                   let data = jsonString.data(using: .utf8),
                   let decoded = try? JSONDecoder().decode(HTMLMetrics.self, from: data) {
                    metrics = decoded
                }

                let clamped = max(60, min(ceil(metrics.height) + 2, 16000))
                let contentMetrics = HTMLContentMetrics(
                    height: clamped,
                    isWide: metrics.isWide,
                    needsHScroll: metrics.needsHScroll,
                    viewportWidth: metrics.viewportWidth
                )

                DispatchQueue.main.async {
                    guard self.loadGeneration == generation else { return }
                    self.hasReportedReadyForGeneration = generation

                    let scrollView = webView.scrollView
                    let enableHScroll = metrics.needsHScroll
                    scrollView.isScrollEnabled = enableHScroll
                    scrollView.bounces = enableHScroll
                    scrollView.alwaysBounceHorizontal = enableHScroll
                    scrollView.showsHorizontalScrollIndicator = enableHScroll
                    scrollView.alwaysBounceVertical = false
                    scrollView.showsVerticalScrollIndicator = false
                    scrollView.isDirectionalLockEnabled = true
                    if !enableHScroll && scrollView.contentOffset.x != 0 {
                        scrollView.setContentOffset(CGPoint(x: 0, y: scrollView.contentOffset.y), animated: false)
                    }

                    var tx = Transaction()
                    tx.disablesAnimations = true
                    withTransaction(tx) {
                        if abs(self.parent.dynamicHeight - clamped) > 2 {
                            self.parent.dynamicHeight = clamped
                        }
                        self.parent.onMetricsMeasured?(contentMetrics)
                    }

                    if metrics.hasPendingImages && remainingImageRechecks > 0 {
                        let delay: TimeInterval = remainingImageRechecks == 2 ? 0.35 : 0.85
                        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak webView] in
                            guard let self, let webView, self.loadGeneration == generation else { return }
                            self.measureAndApplyLayout(
                                in: webView,
                                generation: generation,
                                remainingImageRechecks: remainingImageRechecks - 1
                            )
                        }
                    }
                }
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            if navigationAction.navigationType == .linkActivated,
               let url = navigationAction.request.url {
                let scheme = url.scheme?.lowercased()
                if scheme == "http" || scheme == "https" {
                    openInSafari(url)
                    decisionHandler(.cancel)
                    return
                }
                if scheme == "mailto" || scheme == "tel" {
                    UIApplication.shared.open(url)
                    decisionHandler(.cancel)
                    return
                }
            }
            decisionHandler(.allow)
        }

        private func openInSafari(_ url: URL) {
            guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
                  let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else {
                UIApplication.shared.open(url)
                return
            }
            var presenter = root
            while let presented = presenter.presentedViewController {
                presenter = presented
            }
            let safari = SFSafariViewController(url: url)
            presenter.present(safari, animated: true)
        }
    }
}
