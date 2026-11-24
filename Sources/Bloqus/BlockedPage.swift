import Foundation
import BloqusCore

/// Page affichée à la place d'un site bloqué dans un navigateur.
/// Écrite à côté de la config à chaque lancement (toujours à jour avec l'app).
enum BlockedPage {
    static var url: URL {
        ConfigStore.defaultURL.deletingLastPathComponent().appendingPathComponent("blocked.html")
    }

    static func install() {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try html.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            NSLog("Bloqus: impossible d'écrire la page de blocage : \(error)")
        }
    }

    /// Textes de la page, dans la langue de l'app (échappés pour HTML et JavaScript).
    private static var html: String {
        let t = (
            lang: AppLanguage.running == "en" ? "en" : "fr",
            title: String(localized: "Bloqué — Bloqus"),
            heading: String(localized: "Pas maintenant."),
            thisSite: String(localized: "Ce site"),
            isBlocked: String(localized: "est bloqué pour l'instant."),
            rule: String(localized: "Règle"),
            until: String(localized: "Jusqu'à"),
            requested: String(localized: "Adresse demandée : "),
            blockedSuffix: String(localized: " — bloqué")
        )
        return template
            .replacingOccurrences(of: "{{lang}}", with: t.lang)
            .replacingOccurrences(of: "{{title}}", with: escapeHTML(t.title))
            .replacingOccurrences(of: "{{heading}}", with: escapeHTML(t.heading))
            .replacingOccurrences(of: "{{thisSite}}", with: escapeHTML(t.thisSite))
            .replacingOccurrences(of: "{{isBlocked}}", with: escapeHTML(t.isBlocked))
            .replacingOccurrences(of: "{{rule}}", with: escapeHTML(t.rule))
            .replacingOccurrences(of: "{{until}}", with: escapeHTML(t.until))
            .replacingOccurrences(of: "{{requestedJS}}", with: jsString(t.requested))
            .replacingOccurrences(of: "{{blockedSuffixJS}}", with: jsString(t.blockedSuffix))
    }

    private static func escapeHTML(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    /// Littéral de chaîne JavaScript (guillemets compris).
    private static func jsString(_ s: String) -> String {
        let data = try? JSONEncoder().encode(s)
        return data.flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
    }

    private static let template = """
    <!doctype html>
    <html lang="{{lang}}">
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>{{title}}</title>
    <style>
      :root { --bg: #f6f5f2; --fg: #1d1d1f; --muted: #6e6e73; --accent: #c2410c; --card: #ffffff; --line: #e5e3de; }
      @media (prefers-color-scheme: dark) {
        :root { --bg: #161615; --fg: #f2f2f0; --muted: #a1a1a6; --accent: #fb923c; --card: #1f1f1e; --line: #2e2e2c; }
      }
      * { box-sizing: border-box; }
      body { margin: 0; min-height: 100vh; display: grid; place-items: center; padding: 24px;
             background: var(--bg); color: var(--fg);
             font: 16px/1.5 -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif; }
      main { max-width: 460px; width: 100%; text-align: center; }
      .lock { width: 56px; height: 56px; margin: 0 auto 24px; border-radius: 16px; display: grid; place-items: center;
              background: var(--card); border: 1px solid var(--line); }
      h1 { font-size: 28px; line-height: 1.2; margin: 0 0 8px; letter-spacing: -0.02em; }
      p { margin: 0; color: var(--muted); }
      .site { color: var(--accent); font-weight: 600; }
      .card { margin-top: 28px; padding: 16px 20px; border-radius: 14px; background: var(--card);
              border: 1px solid var(--line); text-align: left; font-size: 14px; }
      .row { display: flex; justify-content: space-between; gap: 16px; padding: 4px 0; }
      .row span:first-child { color: var(--muted); }
      .from { margin-top: 20px; font-size: 12px; color: var(--muted); word-break: break-all; }
    </style>
    </head>
    <body>
    <main>
      <div class="lock" aria-hidden="true">
        <svg width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"
             stroke-linecap="round" stroke-linejoin="round"><rect x="4" y="11" width="16" height="10" rx="2"/>
             <path d="M8 11V7a4 4 0 0 1 8 0v4"/></svg>
      </div>
      <h1>{{heading}}</h1>
      <p><span class="site" id="site">{{thisSite}}</span> {{isBlocked}}</p>
      <div class="card">
        <div class="row"><span>{{rule}}</span><strong id="rule">—</strong></div>
        <div class="row"><span>{{until}}</span><strong id="until">—</strong></div>
      </div>
      <p class="from" id="from"></p>
    </main>
    <script>
      const q = new URLSearchParams(location.search);
      const set = (id, v) => { if (v) document.getElementById(id).textContent = v; };
      set("site", q.get("site"));
      set("rule", q.get("rule"));
      set("until", q.get("until"));
      if (q.get("from")) set("from", {{requestedJS}} + q.get("from"));
      if (q.get("site")) document.title = q.get("site") + {{blockedSuffixJS}};
    </script>
    </body>
    </html>
    """
}
