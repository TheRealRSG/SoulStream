import Foundation

/// Loads the passenger web UI from the app bundle. The HTML/CSS/JS files live
/// under `SoulStream/Resources/GuestWeb` and are copied by the file-system
/// synchronized Xcode group. A tiny built-in fallback keeps the server usable
/// if a resource failed to copy.
nonisolated enum CollaborativeGuestWebAssets {
    static func data(fileName: String) -> Data? {
        let nsName = fileName as NSString
        let name = nsName.deletingPathExtension
        let ext = nsName.pathExtension
        let bundle = Bundle.main
        let subdirectories = ["GuestWeb", "Resources/GuestWeb", "Resources"]
        for subdirectory in subdirectories {
            if let url = bundle.url(forResource: name, withExtension: ext, subdirectory: subdirectory),
               let data = try? Data(contentsOf: url) {
                return data
            }
        }
        if let url = bundle.url(forResource: name, withExtension: ext),
           let data = try? Data(contentsOf: url) {
            return data
        }
        return fallback(fileName: fileName)
    }

    static func contentType(for fileName: String) -> String {
        switch (fileName as NSString).pathExtension.lowercased() {
        case "html": "text/html; charset=utf-8"
        case "css": "text/css; charset=utf-8"
        case "js": "text/javascript; charset=utf-8"
        case "png": "image/png"
        default: "application/octet-stream"
        }
    }

    private static func fallback(fileName: String) -> Data? {
        switch fileName {
        case "index.html":
            return Data(fallbackHTML.utf8)
        case "app.css":
            return Data("body{font-family:-apple-system,sans-serif;background:#0f0d0c;color:#f5f1ee;margin:24px}".utf8)
        case "app.js":
            return Data("document.body.insertAdjacentHTML('beforeend','<p>SoulStream guest page assets failed to load.</p>')".utf8)
        default:
            return nil
        }
    }

    private static let fallbackHTML = """
    <!doctype html>
    <html lang="en">
    <head>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width, initial-scale=1">
      <title>SoulStream</title>
      <link rel="icon" type="image/png" href="/favicon.png">
      <link rel="stylesheet" href="/app.css">
    </head>
    <body>
      <h1>SoulStream</h1>
      <p>Ask the driver to keep SoulStream open, then reload this page.</p>
      <script src="/app.js"></script>
    </body>
    </html>
    """
}
