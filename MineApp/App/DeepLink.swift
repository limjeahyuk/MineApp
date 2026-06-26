import Foundation

/// 방 초대 딥링크 — 공유 메시지에 넣는 https 링크와, 앱을 여는 커스텀 스킴을 한곳에서 만들고 해석한다.
///
/// 흐름: 공유 메시지의 https 링크(`webURL`) → 카카오톡 등에서 탭 → Firebase Hosting 랜딩 페이지
/// → 랜딩 페이지가 `mineapp://join?g=…&c=…` 로 앱을 열거나(설치됨) App Store로 보냄(미설치).
/// 앱이 받는 URL은 항상 커스텀 스킴이고, `parse`가 둘 다(스킴·https) 받아 해석한다.
enum InviteLink {
    /// 앱을 여는 커스텀 스킴 (Info.plist의 CFBundleURLSchemes와 일치해야 한다)
    static let scheme = "mineapp"
    /// 공유 메시지에 들어가는 https 링크의 베이스 — Firebase Hosting(프로젝트 mineapp-aabc8).
    static let webBase = "https://mineapp-aabc8.web.app"

    /// 초대 대상 게임 — 같은 방 코드라도 게임이 달라 어느 화면으로 들어갈지 구분한다.
    enum Game: String {
        case mine      // 지뢰찾기 대전
        case treasure  // 보물찾기 대결
        case touch     // 너에게 닿기를(협동)
    }

    /// 공유용 https 링크 — 카카오톡 등에서 탭하면 랜딩 페이지를 거쳐 앱으로 들어온다.
    static func webURL(game: Game, code: String) -> String {
        "\(webBase)/j?g=\(game.rawValue)&c=\(code)"
    }

    /// 들어온 URL(커스텀 스킴 또는 https)에서 (게임, 정규화된 방 코드)를 파싱한다.
    /// 호스트/경로는 보지 않고 쿼리(`g`/`game`, `c`/`code`)만 읽어 형태 변화에 견고하게 둔다.
    static func parse(_ url: URL) -> (game: Game, code: String)? {
        guard let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        func value(_ names: String...) -> String? {
            for n in names { if let v = items.first(where: { $0.name == n })?.value { return v } }
            return nil
        }
        guard let rawCode = value("c", "code") else { return nil }
        let code = RoomCode.normalize(rawCode)
        guard !code.isEmpty else { return nil }
        let game = Game(rawValue: value("g", "game") ?? "") ?? .mine
        return (game, code)
    }

    /// 파싱 결과를 홈 라우터가 쓰는 GameLaunch(코드로 참가)로 변환한다.
    static func launch(for url: URL) -> GameLaunch? {
        guard let (game, code) = parse(url) else { return nil }
        switch game {
        case .mine:     return .joinRoom(code: code)
        case .treasure: return .treasureOnline(.join(code: code))
        case .touch:    return .touchOnline(.join(code: code))
        }
    }
}

/// 딥링크로 들어온 "방 입장" 요청을 보관해 RootView가 소비한다.
/// onOpenURL은 콜드 런치 시 화면이 뜬 뒤 도착할 수 있어, 여기에 담아 두고 RootView가 onAppear·onChange로 가져간다.
@MainActor
final class DeepLinkRouter: ObservableObject {
    static let shared = DeepLinkRouter()
    private init() {}

    /// RootView가 소비할 대기 중인 입장 요청. 소비 후 nil로 비운다.
    @Published var pendingLaunch: GameLaunch?

    /// onOpenURL에서 받은 URL을 해석해 대기열에 넣는다. 우리 스킴이 아니거나 코드가 없으면 무시.
    func handle(_ url: URL) {
        guard url.scheme?.lowercased() == InviteLink.scheme,
              let launch = InviteLink.launch(for: url) else { return }
        pendingLaunch = launch
    }
}
