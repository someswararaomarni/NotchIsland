import AppKit

/// Reads and controls YouTube, YouTube Music and Netflix playing in a browser tab,
/// by running small JavaScript snippets through AppleScript.
/// Needs "Allow JavaScript from Apple Events" turned on in the browser.
enum BrowserMedia {
    enum Site: String {
        case youtube = "YouTube", youtubeMusic = "YT Music", netflix = "Netflix"
        case prime = "Prime Video", hotstar = "Hotstar", amazonMusic = "Amazon Music", spotifyWeb = "Spotify", other = "Web"
        static func from(url: String) -> Site? {
            if url.contains("music.youtube.com") { return .youtubeMusic }
            if url.contains("youtube.com/watch") || url.contains("youtube.com/shorts") { return .youtube }
            if url.contains("netflix.com/watch") { return .netflix }
            if url.contains("primevideo.com") || url.contains("amazon.com/gp/video") { return .prime }
            if url.contains("hotstar.com") { return .hotstar }
            if url.contains("music.amazon.") { return .amazonMusic }
            if url.contains("open.spotify.com") { return .spotifyWeb }
            return nil
        }
    }

    struct Browser {
        let name: String        // AppleScript application name
        let bundle: String
        let isSafari: Bool
    }

    static func isBrowser(_ bundle: String) -> Bool { browsers.contains { $0.bundle == bundle } }

    static let browsers: [Browser] = [
        Browser(name: "Google Chrome", bundle: "com.google.Chrome", isSafari: false),
        Browser(name: "Arc", bundle: "company.thebrowser.Browser", isSafari: false),
        Browser(name: "Brave Browser", bundle: "com.brave.Browser", isSafari: false),
        Browser(name: "Microsoft Edge", bundle: "com.microsoft.edgemac", isSafari: false),
        Browser(name: "Safari", bundle: "com.apple.Safari", isSafari: true),
    ]

    struct State {
        var browser: Browser
        var tabKey: String = ""   // Chromium: tab id. Safari: "windowID:tabIndex".
        var site: Site
        var title: String
        var artist: String
        var playing: Bool
        var position: Double
        var duration: Double
        var artwork: URL?
        var adShowing: Bool
    }

    /// Last real title per tab URL (Netflix removes the title from the page while controls are hidden).
    private static var remembered: [String: (String, String)] = [:]
    private static let generic: Set<String> = ["Netflix", "Prime Video", "Amazon Prime Video", "Disney+ Hotstar", "JioHotstar", "Hotstar", ""]

    /// Browsers where JavaScript from Apple Events is turned off (so we can show a hint).
    private(set) static var blocked: Set<String> = []

    private static let sep = "|~|"

    /// JavaScript that returns the tab's media state as one string.
    private static let stateJS = """
    (function(){var all=[].slice.call(document.querySelectorAll('video,audio'));var v=all.filter(function(e){return !e.paused;})[0]||all[0];\
    var mus=location.host.indexOf('music.amazon')>=0||location.host.indexOf('open.spotify.com')>=0;\
    if(mus&&navigator.mediaSession&&navigator.mediaSession.metadata&&(!v||v.paused||!v.currentSrc)){v={paused:navigator.mediaSession.playbackState!=='playing',currentTime:0,duration:0};}if(!v)return '';\
    var m=navigator.mediaSession&&navigator.mediaSession.metadata;\
    var t=(m&&m.title)||document.title.replace(/ - YouTube( Music)?$/,'').replace(/ [|] Amazon Music$/,'');\
    var a=(m&&m.artist)||'';var art='';\
    var nf=document.querySelector('[data-uia=video-title]');\
    if(nf){var h=nf.querySelector('h4');t=(h?h.textContent:nf.textContent)||t;\
    var sp=[].slice.call(nf.querySelectorAll('span')).map(function(x){return x.textContent;}).filter(Boolean);if(sp.length)a=sp.join(' · ');}\
    var pt=document.querySelector('.atvwebplayersdk-title-text');if(pt&&pt.textContent){t=pt.textContent;\
    var ps=document.querySelector('.atvwebplayersdk-subtitle-text');a=ps?ps.textContent:a;}\
    if(m&&m.artwork&&m.artwork.length){art=m.artwork[m.artwork.length-1].src;}\
    if(location.host.indexOf('netflix')>=0){var sc=document.createElement('script');sc.textContent="try{var api=netflix.appContext.state.playerApp.getAPI();var vp=api.videoPlayer;var pl=vp.getVideoPlayerBySessionId(vp.getAllPlayerSessionIds()[0]);var md=api.getVideoMetadataByVideoId(pl.getMovieId());var v=md.getVideo()._video;var c=(md.getCurrentVideo()||{})._video;var art=(v.artwork&&v.artwork[0]&&v.artwork[0].url)||(v.boxart&&v.boxart[0]&&v.boxart[0].url)||'';var sub='';if(v.type==='show'&&c){var sn='';try{md.getAllSeasons().forEach(function(x){var sv=x._season||x;(sv.episodes||[]).forEach(function(e){var ev=e._video||e;if(ev.id===c.id){sn=sv.seq;}});});}catch(e){}sub=(sn?'S'+sn+':':'')+'E'+c.seq+' · '+c.title;}else if(v.year){sub=''+v.year;}document.documentElement.setAttribute('data-ni-meta',JSON.stringify({title:v.title,sub:sub,art:art}));}catch(e){}";document.documentElement.appendChild(sc);sc.remove();var nm=document.documentElement.getAttribute('data-ni-meta');if(nm){try{var o=JSON.parse(nm);if(o.title){t=o.title;a=o.sub||a;art=o.art||art;}}catch(e){}}}\
    var tt=function(q){var e=document.querySelector(q);if(!e)return -1;var p=e.textContent.trim().split(':').map(Number);return p.reduce(function(a,b){return a*60+b;},0);};\
    if(location.host.indexOf('open.spotify.com')>=0){var sp=tt('[data-testid=playback-position]'),sd=tt('[data-testid=playback-duration]');if(sp>=0&&sd>0){v={paused:v.paused,currentTime:sp,duration:sd};}}\
    var ad=(document.querySelector('.ad-showing,.ad-interrupting')||document.querySelector('ytmusic-player[player-ui-state_=AD]')||document.querySelector('.ytp-ad-player-overlay,.ytp-ad-module .ytp-ad-text'))?'1':'0';\
    return [t,a,v.paused?'paused':'playing',v.currentTime,isFinite(v.duration)?v.duration:0,art,ad].join('\(sep)');})()
    """

    /// Finds the best media tab (a playing one matching preferTitle first) across running browsers. Call off the main thread.
    static func poll(prefer preferTitle: String? = nil) -> State? {
        var playingFallback: State?
        var fallback: State?
        var titleMatch: State?
        for b in browsers where isRunning(b.bundle) {
            for (url, key, raw) in tabs(in: b) {
                guard let site = Site.from(url: url) else { continue }
                let p = raw.components(separatedBy: sep)
                guard p.count >= 7 else { continue }
                var title = p[0], artist = p[1]
                let pageKey = url   // remember titles per page (Netflix hides them while controls are hidden)
                if generic.contains(title.trimmingCharacters(in: .whitespaces)), let r = remembered[pageKey] {
                    title = r.0; artist = r.1
                } else if !generic.contains(title) {
                    remembered[pageKey] = (title, artist)
                }
                let s = State(browser: b, tabKey: key, site: site, title: title, artist: artist, playing: p[2] == "playing",
                              position: Double(p[3]) ?? 0, duration: Double(p[4]) ?? 0,
                              artwork: URL(string: p[5]), adShowing: p[6] == "1")
                let matchesPrefer = preferTitle.map { t in
                    !t.isEmpty && (s.title.localizedCaseInsensitiveContains(t) || t.localizedCaseInsensitiveContains(s.title))
                } ?? false
                if s.playing {
                    if matchesPrefer { return s }
                    if playingFallback == nil { playingFallback = s }
                } else {
                    if matchesPrefer, titleMatch == nil { titleMatch = s }
                    if fallback == nil { fallback = s }
                }
            }
        }
        return playingFallback ?? titleMatch ?? fallback
    }

    enum Command { case toggle, next, previous, back10, forward10, skipAd, skipIntro }

    static func send(_ cmd: Command, to s: State) {
        if s.site == .spotifyWeb, cmd == .back10 || cmd == .forward10 {
            seek(to: s.position + (cmd == .forward10 ? 10 : -10), in: s); return
        }
        let js: String
        let video = "var v=document.querySelector('video')||document.querySelector('audio');"
        switch cmd {
        case .toggle:
            switch s.site {
            case .youtubeMusic: js = "(document.querySelector('#play-pause-button')||{click(){}}).click();"
            case .amazonMusic: js = "(document.querySelector('music-button[icon-name=play],music-button[icon-name=pause],[aria-label=Play],[aria-label=Pause]')||{click(){}}).click();"
            case .spotifyWeb: js = "(document.querySelector('[data-testid=control-button-playpause]')||{click(){}}).click();"
            default: js = video + "if(v){v.paused?v.play():v.pause();}"
            }
        case .next:
            switch s.site {
            case .youtube: js = "(document.querySelector('.ytp-next-button')||{click(){}}).click();"
            case .youtubeMusic: js = "(document.querySelector('.next-button')||{click(){}}).click();"
            case .netflix: js = "(document.querySelector('[data-uia=next-episode-seamless-button]')||{click(){}}).click();"
            case .amazonMusic: js = "(document.querySelector('music-button[icon-name=next],[aria-label=Next]')||{click(){}}).click();"
            case .spotifyWeb: js = "(document.querySelector('[data-testid=control-button-skip-forward]')||{click(){}}).click();"
            default: js = "(document.querySelector('[class*=next],[aria-label*=Next]')||{click(){}}).click();"
            }
        case .previous:
            switch s.site {
            case .youtube: js = "(document.querySelector('.ytp-prev-button')||{click(){history.back();}}).click();"
            case .youtubeMusic: js = "(document.querySelector('.previous-button')||{click(){}}).click();"
            case .amazonMusic: js = "(document.querySelector('music-button[icon-name=previous],[aria-label=Previous]')||{click(){}}).click();"
            case .spotifyWeb: js = "(document.querySelector('[data-testid=control-button-skip-back]')||{click(){}}).click();"
            case .netflix: js = video + "if(v){v.currentTime=0;}"
            default: js = video + "if(v){v.currentTime=0;}"
            }
        case .back10: js = video + "if(v){v.currentTime=Math.max(0,v.currentTime-10);}"
        case .forward10: js = video + "if(v){v.currentTime=v.currentTime+10;}"
        case .skipAd:
            // YouTube and YT Music share the YouTube player's skip button; YT Music also wraps it.
            js = "(document.querySelector('.ytp-skip-ad-button,.ytp-ad-skip-button,.ytp-ad-skip-button-modern,.ytp-ad-skip-button-container button,ytmusic-player .ytp-skip-ad button,button[id^=skip-button],button[class*=ad-skip]')||{click(){}}).click();"
        case .skipIntro:
            js = "(document.querySelector('[data-uia=player-skip-intro],[data-uia=player-skip-recap],.atvwebplayersdk-skipelement-button,[aria-label*=Skip]')||{click(){}}).click();"
        }
        run(js, in: s)
    }

    /// Sets the playback position of the tab's video (Netflix disallows seeking from scripts; it's skipped there).
    static func seek(to seconds: Double, in s: State) {
        guard s.site != .netflix else { return }
        if s.site == .spotifyWeb, s.duration > 0 {
            // Spotify web plays audio its own way: click its timeline at the right spot, like you would.
            let f = max(0, min(1, seconds / s.duration))
            run("(function(){var bar=document.querySelector('[data-testid=playback-progressbar] [data-testid=progress-bar]')||document.querySelector('[data-testid=progress-bar]');if(!bar)return;var r=bar.getBoundingClientRect();var x=r.left+r.width*\(f),y=r.top+r.height/2;var o={bubbles:true,cancelable:true,clientX:x,clientY:y,pointerId:1,isPrimary:true,button:0};['pointerdown','mousedown','pointerup','mouseup','click'].forEach(function(t){bar.dispatchEvent(t.indexOf('pointer')===0?new PointerEvent(t,o):new MouseEvent(t,o));});})()", in: s)
            return
        }
        run("var v=document.querySelector('video');if(v){v.currentTime=\(seconds);}", in: s)
    }

    /// Brings the browser tab to the front.
    static func show(_ s: State) {
        NSRunningApplication.runningApplications(withBundleIdentifier: s.browser.bundle).first?.activate()
        guard !s.tabKey.isEmpty else { return }
        let script: String
        if s.browser.isSafari {
            let parts = s.tabKey.split(separator: ":")
            guard parts.count == 2 else { return }
            script = """
            tell application "Safari"
              set w to window id \(parts[0])
              set current tab of w to tab \(parts[1]) of w
              set index of w to 1
            end tell
            """
        } else {
            script = """
            tell application "\(s.browser.name)"
              repeat with w in windows
                set i to 0
                repeat with t in tabs of w
                  set i to i + 1
                  if ((id of t) as string) is "\(s.tabKey)" then
                    set active tab index of w to i
                    set index of w to 1
                    return "ok"
                  end if
                end repeat
              end repeat
            end tell
            """
        }
        DispatchQueue.global(qos: .userInitiated).async { _ = runScript(script) }
    }

    // MARK: AppleScript plumbing

    private static func isRunning(_ bundle: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty
    }

    private static func escape(_ js: String) -> String {
        js.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func exec(_ b: Browser, _ js: String) -> String {
        b.isSafari ? "do JavaScript \"\(escape(js))\" in t" : "execute t javascript \"\(escape(js))\""
    }

    /// Returns (url, js result) for every media tab in the browser.
    /// (url, tabKey, js result) for every media tab.
    private static func tabs(in b: Browser) -> [(String, String, String)] {
        let keyExpr = b.isSafari ? "((id of w) as string) & \":\" & ((index of t) as string)" : "((id of t) as string)"
        let script = """
        set out to ""
        tell application "\(b.name)"
          repeat with w in windows
            repeat with t in tabs of w
              set u to URL of t
              set k to \(keyExpr)
              if u contains "youtube.com/watch" or u contains "youtube.com/shorts" or u contains "music.youtube.com" or u contains "netflix.com/watch" or u contains "primevideo.com" or u contains "amazon.com/gp/video" or u contains "hotstar.com" or u contains "music.amazon." or u contains "open.spotify.com" then
                set r to \(exec(b, stateJS))
                if r is not missing value and r is not "" then set out to out & u & "\(sep)" & k & "\(sep)" & r & linefeed
              end if
            end repeat
          end repeat
        end tell
        return out
        """
        let (result, error) = runScript(script)
        if let error, error.contains("JavaScript") {
            blocked.insert(b.name)
        } else if error == nil {
            blocked.remove(b.name)
        }
        return (result ?? "").split(separator: "\n").compactMap { line in
            let parts = line.components(separatedBy: sep)
            guard parts.count > 2 else { return nil }
            return (parts[0], parts[1], parts.dropFirst(2).joined(separator: sep))
        }
    }

    /// Runs `js` in exactly the tab the media is in.
    private static func run(_ js: String, in s: State) {
        guard !s.tabKey.isEmpty else { run(js, in: s.browser, matching: s.site); return }
        let script: String
        if s.browser.isSafari {
            let parts = s.tabKey.split(separator: ":")
            guard parts.count == 2 else { return }
            script = """
            tell application "Safari"
              tell tab \(parts[1]) of window id \(parts[0]) to do JavaScript "\(escape(js))"
            end tell
            """
        } else {
            script = """
            tell application "\(s.browser.name)"
              repeat with w in windows
                repeat with t in tabs of w
                  if ((id of t) as string) is "\(s.tabKey)" then
                    execute t javascript "\(escape(js))"
                    return "ok"
                  end if
                end repeat
              end repeat
            end tell
            """
        }
        _ = runScript(script)
    }

    private static func run(_ js: String, in b: Browser, matching site: Site) {
        let match: String
        switch site {
        case .youtube: match = "u contains \"youtube.com/watch\" or u contains \"youtube.com/shorts\""
        case .youtubeMusic: match = "u contains \"music.youtube.com\""
        case .netflix: match = "u contains \"netflix.com/watch\""
        case .prime: match = "u contains \"primevideo.com\" or u contains \"amazon.com/gp/video\""
        case .hotstar: match = "u contains \"hotstar.com\""
        case .amazonMusic: match = "u contains \"music.amazon.\""
        case .spotifyWeb: match = "u contains \"open.spotify.com\""
        case .other: match = "false"
        }
        let script = """
        tell application "\(b.name)"
          repeat with w in windows
            repeat with t in tabs of w
              set u to URL of t
              if \(match) then
                \(exec(b, js))
                return "ok"
              end if
            end repeat
          end repeat
        end tell
        """
        _ = runScript(script)
    }

    private static func runScript(_ source: String) -> (String?, String?) {
        var err: NSDictionary?
        let out = NSAppleScript(source: source)?.executeAndReturnError(&err).stringValue
        return (out, err?[NSAppleScript.errorMessage] as? String)
    }

    /// Where the setting lives, for the hint in the Music card.
    static func enableHint(for browser: String) -> String {
        browser == "Safari"
            ? "Safari › Settings › Advanced › Show features for web developers, then Develop › Allow JavaScript from Apple Events"
            : "\(browser) › View › Developer › Allow JavaScript from Apple Events"
    }
}
