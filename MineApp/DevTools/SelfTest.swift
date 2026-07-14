import Foundation

/// `MineApp --selftest` 로 실행하면 게임 로직을 헤드리스로 검증하고 종료한다.
/// (UI 없이 GameModel 의 규칙이 실제로 동작하는지 확인)
@MainActor
enum SelfTest {

    static func run() {
        var pass = 0
        var fail = 0
        func check(_ cond: Bool, _ msg: String) {
            if cond { pass += 1; print("  ✅ \(msg)") }
            else { fail += 1; print("  ❌ \(msg)") }
        }

        let offsets = [(-1,-1),(-1,0),(-1,1),(0,-1),(0,1),(1,-1),(1,0),(1,1)]

        for diff in Difficulty.allCases {
            print("\n[\(diff.rawValue)] \(diff.rows)×\(diff.cols), 지뢰 \(diff.mineCount)")

            // ── 1. 초기 상태 (솔로: 빈 보드, 첫 클릭 전 지뢰·오픈 없음) ──
            let g = GameModel()
            g.difficulty = diff
            g.newGame()
            check(g.grid.count == diff.rows, "행 수 = \(diff.rows)")
            check(g.grid.allSatisfy { $0.count == diff.cols }, "열 수 = \(diff.cols)")
            check(g.state == .ready, "초기 상태 ready")
            check(g.minesRemaining == diff.mineCount, "초기 남은 지뢰 = \(diff.mineCount)")
            check(g.grid.flatMap { $0 }.allSatisfy { !$0.isFlagged }, "초기 깃발 없음")
            check(g.grid.flatMap { $0 }.allSatisfy { !$0.isMine }, "첫 클릭 전 지뢰 미배치")
            check(g.grid.flatMap { $0 }.allSatisfy { !$0.isRevealed }, "첫 클릭 전 열린 칸 없음")

            // ── 2. 첫 클릭: 어디를 눌러도 지뢰 아님 + 그때 지뢰 배치 ──────────
            g.reveal(0, 0)
            check(g.state == .playing, "첫 클릭 후 playing")
            check(!g.grid[0][0].isMine, "첫 클릭 칸은 지뢰 아님")
            check(g.grid[0][0].isRevealed, "첫 클릭 칸 열림")
            let placed = g.grid.flatMap { $0 }.filter { $0.isMine }.count
            check(placed == diff.mineCount, "첫 클릭 후 배치된 지뢰 수 = \(placed)")

            let opened0 = g.grid.flatMap { $0 }.filter { $0.isRevealed }
            check(opened0.allSatisfy { !$0.isMine }, "열린 칸은 모두 안전")

            // adjacent 숫자 정확성 검증(닫힌 칸 포함 전수)
            let adjacentCorrect = (0..<diff.rows).allSatisfy { rr in
                (0..<diff.cols).allSatisfy { cc in
                    if g.grid[rr][cc].isMine { return true }
                    let cnt = offsets.reduce(0) { acc, off in
                        let nr = rr + off.0, nc = cc + off.1
                        guard nr >= 0, nr < diff.rows, nc >= 0, nc < diff.cols else { return acc }
                        return acc + (g.grid[nr][nc].isMine ? 1 : 0)
                    }
                    return g.grid[rr][cc].adjacent == cnt
                }
            }
            check(adjacentCorrect, "모든 칸의 주변 지뢰 숫자 정확")

            // 닫힌 안전 칸을 열면 게임 시작(playing)
            findStart: for rr in 0..<diff.rows {
                for cc in 0..<diff.cols where !g.grid[rr][cc].isRevealed && !g.grid[rr][cc].isMine {
                    g.reveal(rr, cc); break findStart
                }
            }
            check(g.state == .playing, "첫 행동(안전 칸) 후 playing")

            // ── 3. 깃발 토글 ──────────────────────────────
            findClosed: for rr in 0..<diff.rows {
                for cc in 0..<diff.cols where !g.grid[rr][cc].isRevealed {
                    let before = g.minesRemaining
                    g.toggleFlag(rr, cc)
                    check(g.grid[rr][cc].isFlagged, "깃발 표시 on")
                    check(g.minesRemaining == before - 1, "남은 지뢰 -1")
                    g.toggleFlag(rr, cc)
                    check(!g.grid[rr][cc].isFlagged && g.minesRemaining == before, "깃발 해제 복구")
                    break findClosed
                }
            }

            // ── 4. 승리 판정 ──────────────────────────────
            let gw = GameModel()
            gw.difficulty = diff
            gw.newGame()
            for rr in 0..<diff.rows {
                for cc in 0..<diff.cols where !gw.grid[rr][cc].isMine && !gw.grid[rr][cc].isRevealed {
                    gw.reveal(rr, cc)
                }
            }
            check(gw.state == .won, "모든 안전 칸 오픈 → 승리")

            // ── 5. 패배 판정 ──────────────────────────────
            let gl = GameModel()
            gl.difficulty = diff
            gl.newGame()
            gl.reveal(0, 0)   // 첫 클릭으로 지뢰 배치((0,0)은 안전 보장)
            var mine: (Int, Int)?
            search: for rr in 0..<diff.rows {
                for cc in 0..<diff.cols where gl.grid[rr][cc].isMine {
                    mine = (rr, cc); break search
                }
            }
            if let (mr, mc) = mine {
                gl.reveal(mr, mc)
                check(gl.state == .lost, "지뢰 클릭 → 패배")
                check(gl.grid[mr][mc].exploded, "밟은 지뢰 exploded 표시")
                check(gl.grid.flatMap { $0 }.filter { $0.isMine }.allSatisfy { $0.isRevealed },
                      "패배 시 모든 지뢰 공개")
            }
        }

        // ── 멀티(레이스): 시드 기반 결정적 보드 ──────────
        print("\n[멀티] 시드 기반 결정적 보드")
        func layout(_ g: GameModel) -> [Bool] { g.grid.flatMap { $0 }.map { $0.isMine } }
        let m1 = GameModel(); m1.difficulty = .intermediate
        m1.startSeededGame(seed: 0xABCDEF, safeR: 8, safeC: 8)
        let m2 = GameModel(); m2.difficulty = .intermediate
        m2.startSeededGame(seed: 0xABCDEF, safeR: 8, safeC: 8)
        let m3 = GameModel(); m3.difficulty = .intermediate
        m3.startSeededGame(seed: 0x123456, safeR: 8, safeC: 8)
        check(layout(m1) == layout(m2), "같은 시드 → 동일한 지뢰 배치")
        check(layout(m1) != layout(m3), "다른 시드 → 다른 지뢰 배치")
        check(layout(m1).filter { $0 }.count == Difficulty.intermediate.mineCount, "시드 보드 지뢰 수 = 40")
        check(m1.state == .playing, "시드 게임 시작 → playing")
        check(m1.grid[8][8].isRevealed && !m1.grid[8][8].isMine, "지정 안전 칸 미리 열림")

        // ── 합동(협동): 같은 보드 공유 — 함께 승리 / 함께 패배 ──────────
        print("\n[합동] 공유 보드 협동 (함께 승/패)")
        let ca = GameModel(); ca.difficulty = .beginner
        let cb = GameModel(); cb.difficulty = .beginner
        // A의 동작이 B의 공유 보드에 그대로 전달되도록 연결(서버 동기화 흉내).
        ca.onPushReveal = { safe, exploded in
            cb.applySharedState(SharedBoardState(revealed: safe, exploded: exploded))
        }
        ca.startSeededGame(seed: 0xC007, safeR: 4, safeC: 4, rule: .coop, shared: true)
        cb.startSeededGame(seed: 0xC007, safeR: 4, safeC: 4, rule: .coop, shared: true)
        check(ca.state == .playing && cb.state == .playing, "합동: 양쪽 시작 playing")
        check(layout(ca) == layout(cb), "합동: 같은 시드 → 양쪽 동일 보드")

        // A가 안전한 닫힌 칸을 열면 B 화면에도 반영된다.
        var coSafe: (Int, Int)?
        findCoSafe: for r in 0..<ca.rows {
            for c in 0..<ca.cols where !ca.grid[r][c].isMine && !ca.grid[r][c].isRevealed {
                coSafe = (r, c); break findCoSafe
            }
        }
        if let (sr, sc) = coSafe {
            ca.reveal(sr, sc)
            check(cb.grid[sr][sc].isRevealed, "합동: A가 연 칸이 B 화면에 반영")
        } else {
            check(false, "합동: 열 안전 칸을 못 찾음")
        }

        // A가 지뢰를 밟으면 A·B 둘 다 즉시 패배(함께 실패).
        var coMine: (Int, Int)?
        findCoMine: for r in 0..<ca.rows {
            for c in 0..<ca.cols where ca.grid[r][c].isMine {
                coMine = (r, c); break findCoMine
            }
        }
        if let (mr, mc) = coMine {
            ca.reveal(mr, mc)
            check(ca.state == .lost, "합동: 지뢰 밟은 본인 패배")
            check(cb.state == .lost, "합동: 파트너도 함께 패배")
        } else {
            check(false, "합동: 지뢰 칸을 못 찾음")
        }

        // 새 판에서 모든 안전 칸을 열면 함께 승리.
        let cw = GameModel(); cw.difficulty = .beginner
        cw.startSeededGame(seed: 0xC008, safeR: 4, safeC: 4, rule: .coop, shared: true)
        for r in 0..<cw.rows {
            for c in 0..<cw.cols where !cw.grid[r][c].isMine && !cw.grid[r][c].isRevealed {
                cw.reveal(r, c)
            }
        }
        check(cw.state == .won, "합동: 모든 안전 칸 열면 함께 승리")

        // ── 지뢰 대결(score): 점수 = 차지한 지뢰(맞힌 깃발 +1) − 틀린 깃발(−1) ──────────
        print("\n[지뢰 대결] 점수 = 맞힌 깃발 +1 / 틀린 깃발 −1")
        let dg = GameModel(); dg.difficulty = .beginner
        dg.startSeededGame(seed: 0xD0E1, safeR: 4, safeC: 4, rule: .score, shared: true)
        check(dg.state == .playing, "대결: 시작 playing")
        check(dg.myDuelScore == 0 && dg.oppDuelScore == 0, "대결: 시작 점수 0:0")

        // 내가 지뢰에 깃발 → 차지(+1)
        var dMine: (Int, Int)?
        findDMine: for r in 0..<dg.rows {
            for c in 0..<dg.cols where dg.grid[r][c].isMine && !dg.grid[r][c].isRevealed {
                dMine = (r, c); break findDMine
            }
        }
        if let (mr, mc) = dMine {
            dg.toggleFlag(mr, mc)
            check(dg.myMineFlags == 1 && dg.myDuelScore == 1, "대결: 지뢰에 깃발 → 내 점수 +1")
        } else { check(false, "대결: 지뢰 칸을 못 찾음") }

        // 내가 안전 칸에 깃발(오답) → −1 (순점수 다시 0)
        func freshSafe() -> (Int, Int)? {
            for r in 0..<dg.rows {
                for c in 0..<dg.cols where !dg.grid[r][c].isMine && !dg.grid[r][c].isRevealed && dg.grid[r][c].flagOwner == nil {
                    return (r, c)
                }
            }
            return nil
        }
        if let (sr, sc) = freshSafe() {
            dg.toggleFlag(sr, sc)
            check(dg.myWrongFlags == 1 && dg.myDuelScore == 0, "대결: 안전칸 오답 깃발 → 내 점수 −1(순 0)")
        } else { check(false, "대결: 안전 칸을 못 찾음") }

        // 상대가 안전 칸에 깃발(오답) → 상대 점수 −1 (공유 보드에서 바로 계산)
        if let (or, oc) = freshSafe() {
            dg.applySharedState(SharedBoardState(oppFlags: [or * dg.cols + oc]))
            check(dg.oppWrongFlags == 1 && dg.oppDuelScore == -1, "대결: 상대 오답 깃발 → 상대 점수 −1")
        } else { check(false, "대결: 상대용 안전 칸을 못 찾음") }

        // ── 자동깃발(아이템): 숫자칸 주변 지뢰에 깃발, 차감/충전, 잘못된 대상 거부 ──────────
        print("\n[자동깃발] 숫자칸 주변 지뢰 자동 깃발 아이템")
        let nb8 = [(-1,-1),(-1,0),(-1,1),(0,-1),(0,1),(1,-1),(1,0),(1,1)]
        for diff in Difficulty.allCases {
            var inv = 3                          // 보유 자동깃발 인벤토리(주입)
            let ig = GameModel()
            ig.autoFlagSupplier = { inv }
            ig.onConsumeAutoFlag = { inv -= 1 }
            ig.startSolo(difficulty: diff)
            check(ig.autoFlagTickets == 3, "\(diff.rawValue): 새 판 티켓 = 보유 인벤토리(3개)")
            ig.reveal(0, 0)                     // 첫 클릭(지뢰 배치 + 영역 오픈)
            let before = ig.autoFlagTickets

            // 닫힌 미발견 지뢰가 주변에 있는 '열린 숫자칸'을 찾는다
            func closedMineNeighbors(_ r: Int, _ c: Int) -> [(Int, Int)] {
                nb8.compactMap { (dr, dc) in
                    let nr = r + dr, nc = c + dc
                    guard nr >= 0, nr < ig.rows, nc >= 0, nc < ig.cols else { return nil }
                    let n = ig.grid[nr][nc]
                    return (n.isMine && !n.isFlagged && !n.isRevealed) ? (nr, nc) : nil
                }
            }
            var target: (Int, Int)?
            findNum: for r in 0..<ig.rows {
                for c in 0..<ig.cols where ig.grid[r][c].isRevealed && !ig.grid[r][c].isMine && ig.grid[r][c].adjacent > 0 {
                    if !closedMineNeighbors(r, c).isEmpty { target = (r, c); break findNum }
                }
            }
            if let (tr, tc) = target {
                let expect = closedMineNeighbors(tr, tc)
                let used = ig.useAutoFlag(tr, tc)
                check(used, "\(diff.rawValue): 숫자칸에 자동깃발 사용됨")
                check(expect.allSatisfy { ig.grid[$0.0][$0.1].isFlagged },
                      "\(diff.rawValue): 주변 지뢰 \(expect.count)개 전부 깃발")
                check(ig.state == .playing, "\(diff.rawValue): 자동깃발 후에도 진행 중(안 죽음)")
                check(ig.autoFlagTickets == before - 1, "\(diff.rawValue): 티켓 1 차감")
                check(inv == before - 1, "\(diff.rawValue): 보유 인벤토리도 1 차감")
            } else {
                check(false, "\(diff.rawValue): 대상 숫자칸 못 찾음")
            }
        }
        // 잘못된 대상 거부 + 소진/재충전 (보유 1개로 검증)
        var zinv = 1
        let z = GameModel()
        z.autoFlagSupplier = { zinv }
        z.onConsumeAutoFlag = { zinv -= 1 }
        z.startSolo(difficulty: .beginner)
        z.reveal(0, 0)
        check(z.autoFlagTickets == 1, "보유 1개 → 티켓 1개")
        // 닫힌 칸엔 못 쓴다(false, 티켓 보존)
        findClosed: for r in 0..<z.rows {
            for c in 0..<z.cols where !z.grid[r][c].isRevealed {
                check(!z.useAutoFlag(r, c) && z.autoFlagTickets == 1, "닫힌 칸엔 자동깃발 불가(티켓 보존)")
                break findClosed
            }
        }
        // 열린 숫자칸에 써서 소진
        var firstUse = false
        findUse: for r in 0..<z.rows {
            for c in 0..<z.cols where z.grid[r][c].isRevealed && !z.grid[r][c].isMine && z.grid[r][c].adjacent > 0 {
                if z.useAutoFlag(r, c) { firstUse = true; break findUse }
            }
        }
        check(firstUse && z.autoFlagTickets == 0 && zinv == 0, "숫자칸 사용 후 티켓·보유 0개")
        // 티켓 0개면 또 다른 숫자칸에도 못 쓴다
        var again = true
        findUse2: for r in 0..<z.rows {
            for c in 0..<z.cols where z.grid[r][c].isRevealed && !z.grid[r][c].isMine && z.grid[r][c].adjacent > 0 {
                again = z.useAutoFlag(r, c); break findUse2
            }
        }
        check(!again, "티켓 0개면 사용 불가(false)")
        zinv = 2                  // 보유를 다시 채우면 새 판에서 반영된다
        z.newGame()
        check(z.autoFlagTickets == 2, "새 판 → 현재 보유 인벤토리(2개) 반영")

        // 기본(솔로) 모드: 난이도별 한 판 상한(초급 3·중급 3·고급 5·최고급 7) — 보유가 넉넉할 때 상한까지만 채워진다
        let expectedCap: [Difficulty: Int] = [.beginner: 3, .intermediate: 3, .expert: 5, .ultimate: 7]
        for diff in Difficulty.allCases {
            check(GameModel.soloAutoFlagCap(diff) == expectedCap[diff],
                  "\(diff.rawValue): 솔로 자동깃발 상한 \(expectedCap[diff] ?? -1)")
            let cg = GameModel()
            cg.autoFlagSupplier = { 99 }          // 보유는 충분 → 상한이 실제 티켓을 결정
            cg.startSolo(difficulty: diff)
            check(cg.autoFlagTickets == expectedCap[diff],
                  "\(diff.rawValue): 새 판 티켓이 난이도 상한(\(expectedCap[diff] ?? -1))으로 잘림")
        }

        // ── 확성기(아이템): 너에게 닿기를 전용 — 내 최근 위치를 파트너에게 핑 ──────────
        print("\n[확성기] 너에게 닿기를 전용 위치 알림 아이템")
        var minv = 2
        let tm = TouchModel(size: 80)
        tm.megaphoneSupplier = { minv }
        tm.onConsumeMegaphone = { minv -= 1 }
        var pinged: [Int] = []
        tm.onMegaphone = { idx in pinged.append(idx) }
        tm.startShared(seed: 0xBEEF, asHost: true)   // supplier 주입 후 새 판 → 티켓 충전
        check(tm.megaphoneTickets == 2, "확성기: 새 판 티켓 = 보유 인벤토리(2개)")
        check(tm.state == .playing, "확성기: 시작 playing")

        // 시작 직후엔 아직 손수 연 칸이 없으니 내 시작점을 알린다
        let mUse1 = tm.useMegaphone()
        let startIdx = tm.myStart.0 * tm.size + tm.myStart.1
        check(mUse1, "확성기: 사용 성공")
        check(tm.megaphoneTickets == 1 && minv == 1, "확성기: 티켓·보유 1 차감")
        check(pinged.last == startIdx, "확성기: 시작 직후엔 내 시작점을 핑")

        // 칸을 열면 '가장 최근에 연 칸'으로 핑 위치가 갱신된다
        var mFront: (Int, Int)?
        findMFront: for r in 0..<tm.size {
            for c in 0..<tm.size where !tm.grid[r][c].isRevealed && !tm.grid[r][c].isMine && tm.isFrontier(r, c) {
                mFront = (r, c); break findMFront
            }
        }
        if let (fr, fc) = mFront {
            tm.tap(fr, fc)
            let used2 = tm.useMegaphone()
            check(used2, "확성기: 두 번째 사용 성공")
            check(pinged.last == fr * tm.size + fc, "확성기: 가장 최근에 연 칸으로 핑 갱신")
            check(tm.megaphoneTickets == 0 && minv == 0, "확성기: 소진(티켓·보유 0)")
        } else {
            check(false, "확성기: 진행할 프런티어 칸을 못 찾음")
        }

        // 소진되면 더는 못 쓰고 핑도 안 나간다
        let pingsBefore = pinged.count
        check(!tm.useMegaphone(), "확성기: 티켓 0개면 사용 불가(false)")
        check(pinged.count == pingsBefore, "확성기: 소진 후엔 핑이 더 안 나감")

        // 새 판에서 현재 보유 인벤토리에서 다시 충전된다(한 판 상한 2까지 — 보유가 더 많아도)
        minv = 3
        tm.startShared(seed: 0xBEEF, asHost: true)
        check(tm.megaphoneTickets == 2, "확성기: 새 판 티켓 = 한 판 상한(2), 보유(3개)가 더 많아도")

        // ── 협동 황금지뢰(자연 생성): 보드에 배치 + 호스트/게스트 동일 + 깃발 발견 시 보상 1회 ──────────
        print("\n[협동 황금지뢰] 자연 생성 + 깃발 발견 보상")
        let gHost = TouchModel(size: 80)
        let gGuest = TouchModel(size: 80)
        var gRewards = 0
        gHost.onGoldenMineFound = { gRewards += 1 }
        gHost.startShared(seed: 0xC0DE, asHost: true)
        gGuest.startShared(seed: 0xC0DE, asHost: false)
        var hostGolds: [Int] = [], guestGolds: [Int] = []
        for r in 0..<gHost.size {
            for c in 0..<gHost.size {
                if gHost.grid[r][c].isGolden {
                    hostGolds.append(r * gHost.size + c)
                    check(gHost.grid[r][c].isMine, "협동 황금: 황금 칸은 반드시 지뢰")
                }
                if gGuest.grid[r][c].isGolden { guestGolds.append(r * gGuest.size + c) }
            }
        }
        check(TouchModel.goldenMineRange.contains(hostGolds.count),
              "협동 황금: 자연 생성 개수 5~10 범위 (실제 \(hostGolds.count))")
        check(hostGolds == guestGolds, "협동 황금: 같은 시드면 호스트·게스트 황금 개수·위치 동일")

        // 첫 황금지뢰를 깃발로 발견 → 보상 1회, 껐다 켜도 중복 보상 없음
        if let first = hostGolds.first {
            let gr = first / gHost.size, gc = first % gHost.size
            gHost.toggleFlag(gr, gc)
            check(gRewards == 1, "협동 황금: 깃발 발견 시 보상 1회")
            gHost.toggleFlag(gr, gc)   // 깃발 해제
            gHost.toggleFlag(gr, gc)   // 다시 깃발
            check(gRewards == 1, "협동 황금: 깃발 토글해도 중복 보상 없음")
        } else {
            check(false, "협동 황금: 발견할 황금지뢰가 없음")
        }

        // ── 시드 판: 판 코드 (왕복 / 재현성 / 거부) ──────────
        print("\n[시드 판] 판 코드")
        for diff in Difficulty.allCases {
            let seed: UInt64 = 0x1234_ABCD
            let code = GameModel.makeCode(difficulty: diff, seed: seed)
            if let (pd, ps) = GameModel.parse(code: code) {
                check(pd == diff && ps == seed, "\(diff.rawValue): 코드 왕복 복원 (\(code))")
            } else {
                check(false, "\(diff.rawValue): 코드 파싱 실패 (\(code))")
            }
        }

        // startSeeded: 첫 클릭 전엔 빈 보드(지뢰 미배치). 같은 시드 + 같은 첫 클릭 → 같은 보드.
        let v1 = GameModel(); v1.difficulty = .intermediate; v1.startSeeded(seed: 0xBEEF)
        let v2 = GameModel(); v2.difficulty = .intermediate; v2.startSeeded(seed: 0xBEEF)
        check(v1.state == .ready, "시드 판: 첫 행동 전 ready (타이머 멈춤)")
        check(v1.grid.flatMap { $0 }.allSatisfy { !$0.isRevealed }, "시드 판: 시작 시 열린 칸 없음")
        check(v1.grid.flatMap { $0 }.allSatisfy { !$0.isMine }, "시드 판: 첫 클릭 전 지뢰 미배치")
        v1.reveal(5, 5); v2.reveal(5, 5)
        check(layout(v1) == layout(v2), "시드 판: 같은 시드+같은 첫 클릭 → 동일 배치")
        check(!v1.grid[5][5].isMine, "시드 판: 첫 클릭 칸은 지뢰 아님")
        let rev1 = v1.grid.flatMap { $0 }.map { $0.isRevealed }
        let rev2 = v2.grid.flatMap { $0 }.map { $0.isRevealed }
        check(rev1 == rev2, "시드 판: 같은 시드+같은 첫 클릭 → 동일 열림")
        check(v1.grid.flatMap { $0 }.filter { $0.isRevealed }.allSatisfy { !$0.isMine }, "시드 판: 열린 칸은 모두 안전")
        check(layout(v1).filter { $0 }.count == Difficulty.intermediate.mineCount, "시드 판: 지뢰 수 = 40")

        // 코드가 다르면 보드도 다름 (같은 첫 클릭 기준)
        let v1b = GameModel(); v1b.difficulty = .intermediate; v1b.startSeeded(seed: 0xFEED)
        v1b.reveal(5, 5)
        check(layout(v1) != layout(v1b), "시드 판: 다른 시드 → 다른 배치")

        // boardCode → loadCode 로 같은 판 복원 (같은 첫 클릭 → 동일 보드)
        let vc = GameModel(); vc.difficulty = .expert; vc.startSeeded(seed: 0xC0FFEE)
        if let code = vc.boardCode {
            let v3 = GameModel()
            check(v3.loadCode(code), "boardCode 로 불러오기 성공 (\(code))")
            check(v3.difficulty == .expert, "불러온 난이도 일치")
            vc.reveal(3, 3); v3.reveal(3, 3)
            check(layout(v3) == layout(vc), "같은 코드+같은 첫 클릭 → 동일 배치")
        } else {
            check(false, "boardCode 생성 실패")
        }

        // 입력 정규화 / 잘못된 코드 거부
        check(GameModel.parse(code: "i 3f8a2c") != nil, "소문자/공백 코드도 허용")
        check(GameModel.parse(code: "") == nil, "빈 코드 거부")
        check(GameModel.parse(code: "Z-123") == nil, "알 수 없는 난이도 글자 거부")
        check(GameModel.parse(code: "I-") == nil, "시드 없는 코드 거부")

        // 시작점: ready → 첫 행동(안전 칸 열기) → playing
        let vp = GameModel(); vp.difficulty = .beginner; vp.startSeeded(seed: 0xABC)
        check(vp.state == .ready, "시드 판: 시작 전 ready")
        check(vp.elapsed == 0, "시드 판: 시작 전 경과 0")
        findVP: for rr in 0..<vp.rows {
            for cc in 0..<vp.cols where !vp.grid[rr][cc].isRevealed && !vp.grid[rr][cc].isMine {
                vp.reveal(rr, cc); break findVP
            }
        }
        check(vp.state == .playing, "시드 판: 첫 행동 → playing")

        // 최고급 난이도
        print("\n[최고급] 40×20 초대형")
        check(Difficulty.ultimate.rows == 40 && Difficulty.ultimate.cols == 20, "최고급 = 40×20")
        check(Difficulty.ultimate.mineCount == 190, "최고급 지뢰 = 190")
        check(Difficulty.ultimate.prefersLandscape, "최고급은 세로 기본 + 가로 허용")
        check(GameModel.parse(code: "U-1Z")?.0 == .ultimate, "최고급 코드(U) 파싱")

        // ── 이어하기: 진행 중 솔로 판 스냅샷 → 저장/복원 왕복 동일성 ──────────
        print("\n[이어하기] 솔로 진행 판 스냅샷·복원")
        let rs = GameModel(); rs.difficulty = .intermediate; rs.startSeeded(seed: 0x9111)
        check(rs.makeResumeSnapshot() == nil, "이어하기: 첫 클릭 전(ready)엔 스냅샷 없음")
        rs.reveal(7, 7)   // 첫 클릭 → playing + 지뢰 배치
        var flagged = 0
        flagLoop: for r in 0..<rs.rows {
            for c in 0..<rs.cols where !rs.grid[r][c].isRevealed {
                rs.toggleFlag(r, c); flagged += 1
                if flagged >= 3 { break flagLoop }
            }
        }
        check(rs.state == .playing, "이어하기: 진행 중(playing)")
        if let snap = rs.makeResumeSnapshot() {
            check(true, "이어하기: 진행 중 스냅샷 생성")
            SoloResumeStore.save(snap)
            let loaded = SoloResumeStore.load()
            check(loaded != nil, "이어하기: UserDefaults 저장/불러오기 왕복")
            SoloResumeStore.clear()
            check(SoloResumeStore.load() == nil, "이어하기: clear 후 비어 있음")

            let r2 = GameModel()
            r2.restore(from: loaded ?? snap)
            check(r2.difficulty == rs.difficulty, "이어하기: 난이도 복원")
            check(r2.seed == rs.seed, "이어하기: 시드 복원")
            check(r2.state == .playing, "이어하기: 복원 후 playing")
            check(r2.elapsed == snap.elapsed, "이어하기: 경과 시간 복원")
            let same = (0..<rs.rows).allSatisfy { r in
                (0..<rs.cols).allSatisfy { c in
                    let a = rs.grid[r][c], b = r2.grid[r][c]
                    return a.isMine == b.isMine && a.isRevealed == b.isRevealed &&
                           a.isFlagged == b.isFlagged && a.exploded == b.exploded &&
                           a.adjacent == b.adjacent
                }
            }
            check(same, "이어하기: 복원된 보드가 원본과 완전히 동일")
            check(r2.minesRemaining == rs.minesRemaining, "이어하기: 남은 지뢰 수 동일")
        } else {
            check(false, "이어하기: 진행 중 스냅샷 생성")
        }
        // 레이스(비솔로) 판은 이어하기 대상이 아니다.
        let rraceSnap = GameModel(); rraceSnap.difficulty = .beginner
        rraceSnap.startSeededGame(seed: 0x55, safeR: 4, safeC: 4)
        check(rraceSnap.makeResumeSnapshot() == nil, "이어하기: 레이스 판은 스냅샷 제외")

        // ── 자연 황금지뢰(솔로/대전): 보드에 1~2개 배치 + 깃발 발견 시 개당 보상(중복 없음) ──────────
        print("\n[자연 황금지뢰] 솔로/대전 자연 배치 + 깃발 발견 보상")
        let gm = GameModel()
        var gmRewards = 0
        gm.onGoldenMineFound = { gmRewards += 1 }
        gm.startSolo(difficulty: .expert)
        gm.reveal(0, 0)                        // 첫 클릭 → 지뢰 배치 + playing
        var golds: [(Int, Int)] = []
        for r in 0..<gm.rows {
            for c in 0..<gm.cols where gm.grid[r][c].isGolden {
                golds.append((r, c))
                check(gm.grid[r][c].isMine, "자연 황금: 황금 칸은 반드시 지뢰")
            }
        }
        check((1...2).contains(golds.count), "자연 황금: 솔로 보드에 1~2개 배치 (실제 \(golds.count))")
        // 첫 황금지뢰를 깃발로 발견 → 보상 1회, 껐다 켜도 중복 없음
        if let (gr, gc) = golds.first {
            gm.toggleFlag(gr, gc)
            check(gmRewards == 1, "자연 황금: 깃발 발견 시 보상 1회")
            gm.toggleFlag(gr, gc); gm.toggleFlag(gr, gc)   // 해제 후 재깃발
            check(gmRewards == 1, "자연 황금: 깃발 토글해도 중복 보상 없음")
        } else {
            check(false, "자연 황금: 발견할 황금지뢰가 없음")
        }

        // ── 레이더(아이템): 남은 숫자칸 3칸 랜덤 오픈 + 난이도별 상한(초1·중1·고2·초고3) ──────────
        print("\n[레이더] 남은 숫자칸 3칸 오픈 + 난이도별 상한")
        func revealedCells(_ g: GameModel) -> Int {
            var n = 0
            for r in 0..<g.rows { for c in 0..<g.cols where g.grid[r][c].isRevealed { n += 1 } }
            return n
        }
        var rdInv = 9                          // 보유 레이더(주입) — 고급 상한 2로 클램프
        let rd = GameModel()
        rd.radarSupplier = { rdInv }
        rd.onConsumeRadar = { rdInv -= 1 }
        rd.startSolo(difficulty: .expert)
        check(rd.radarTickets == 2, "레이더: 고급 새 판 티켓 = radarCap(2), 보유가 더 많아도")
        rd.reveal(0, 0)                        // 첫 클릭 → 지뢰 배치 + 일부 오픈
        let rdBefore = revealedCells(rd)
        check(rd.useRadar(), "레이더: 발동 성공(true)")
        check(rd.radarTickets == 1 && rdInv == 8, "레이더: 발동 시 티켓·인벤토리 1개 차감")
        check(revealedCells(rd) - rdBefore == 3, "레이더: 숫자칸 정확히 3칸 오픈")
        // 연 칸은 모두 비지뢰 숫자칸(빈칸 플러드 없음)
        var rdBadCell = false
        for r in 0..<rd.rows {
            for c in 0..<rd.cols where rd.grid[r][c].isRevealed {
                if rd.grid[r][c].isMine { rdBadCell = true }
            }
        }
        check(!rdBadCell, "레이더: 연 칸에 지뢰 없음")
        // 난이도별 상한 확인
        for (d, cap) in [(Difficulty.beginner, 1), (.intermediate, 1), (.expert, 2), (.ultimate, 3)] {
            let g = GameModel(); g.radarSupplier = { 9 }; g.startSolo(difficulty: d)
            check(g.radarTickets == cap, "레이더: \(d.rawValue) 한 판 상한 \(cap) (실제 \(g.radarTickets))")
        }
        // 보유 0이면 티켓 0 + 발동 불가
        let rd0 = GameModel(); rd0.radarSupplier = { 0 }; rd0.startSolo(difficulty: .expert)
        rd0.reveal(0, 0)
        check(rd0.radarTickets == 0, "레이더: 보유 0 → 티켓 0")
        check(!rd0.useRadar(), "레이더: 보유 0이면 발동 불가(false)")

        // ── 칭호 카탈로그 무결성(순수 데이터 — RankingStore/Firebase 미접근이라 init 시점에도 안전) ──
        print("\n[칭호 카탈로그]")
        let titleIDs = Title.all.map(\.id)
        check(Set(titleIDs).count == titleIDs.count, "칭호 id 유일")
        let titleNames = Title.all.map(\.name)
        check(Set(titleNames).count == titleNames.count, "칭호 이름 유일(배지 색 복원 byName의 전제)")
        check(Title.all.allSatisfy { Title.named(id: $0.id)?.id == $0.id }, "named(id:) 라운드트립")
        check(Title.all.allSatisfy { Title.byName($0.name)?.id == $0.id }, "byName(name:) 라운드트립")
        check(!Title.achievements.isEmpty, "업적형 칭호 존재")
        check(Title.achievements.allSatisfy { $0.goal != nil }, "업적형 칭호는 모두 조건(goal) 보유")
        check(Title.purchasables.allSatisfy { ($0.purchaseCost ?? 0) > 0 }, "구매형 칭호는 비용 > 0")
        check(Title.all.filter { $0.hidden }.allSatisfy { $0.goal != nil }, "히든 칭호는 업적형(조건 보유)")
        check(!Title.starterIDs.isEmpty, "스타터 칭호 존재")
        print("  · 전체 \(Title.all.count) (업적 \(Title.achievements.count) · 구매 \(Title.purchasables.count) · 히든 \(Title.all.filter { $0.hidden }.count))")

        // ── 일일 도전과제 카탈로그 무결성(순수 데이터 — RankingStore 미접근이라 init 시점에도 안전) ──
        print("\n[일일 도전과제]")
        let dailyKinds = DailyChallenge.pool.map { $0.kind.rawValue }
        check(Set(dailyKinds).count == dailyKinds.count, "일일 미션 kind 유일")
        check(DailyChallenge.pool.count >= DailyChallenge.dailyCount, "풀 크기 ≥ 하루 노출 개수")
        check(DailyChallenge.pool.allSatisfy { $0.goal > 0 && $0.reward > 0 }, "일일 미션 목표·보상 > 0")
        check(DailyKind.allCases.allSatisfy { DailyChallenge.named($0) != nil }, "모든 kind가 풀에 존재(named 라운드트립)")
        // 오늘의 선택: 정확히 dailyCount개 · 서로 다른 kind · 결정적(두 번 호출 동일)
        let sampleDay = "2026-06-24"
        let picked = DailyChallenge.forDay(sampleDay)
        check(picked.count == DailyChallenge.dailyCount, "forDay: 정확히 \(DailyChallenge.dailyCount)개")
        check(Set(picked.map { $0.kind }).count == picked.count, "forDay: 서로 다른 kind")
        check(DailyChallenge.forDay(sampleDay).map { $0.id } == picked.map { $0.id }, "forDay: 같은 날짜면 결정적")
        // 회전: 며칠치 중 적어도 두 가지 조합(매일 고정 아님)
        let sampleDays = ["2026-06-24", "2026-06-25", "2026-06-26", "2026-06-27", "2026-06-28", "2026-06-29", "2026-06-30"]
        let combos = Set(sampleDays.map { DailyChallenge.forDay($0).map { $0.kind.rawValue }.sorted().joined(separator: ",") })
        check(combos.count >= 2, "forDay: 날짜에 따라 풀이 회전(전부 동일하지 않음)")
        print("  · 풀 \(DailyChallenge.pool.count) · 하루 노출 \(DailyChallenge.dailyCount) · 예시일 보상 합 \(picked.reduce(0) { $0 + $1.reward })코인")

        print("\n──────────────────────────────")
        print("결과: \(pass) PASS / \(fail) FAIL")
        exit(fail == 0 ? 0 : 1)
    }
}
