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

            // ── 1. 초기 상태 ──────────────────────────────
            let g = GameModel()
            g.difficulty = diff
            g.newGame()
            check(g.grid.count == diff.rows, "행 수 = \(diff.rows)")
            check(g.grid.allSatisfy { $0.count == diff.cols }, "열 수 = \(diff.cols)")
            check(g.state == .ready, "초기 상태 ready")
            check(g.minesRemaining == diff.mineCount, "초기 남은 지뢰 = \(diff.mineCount)")
            check(g.grid.flatMap { $0 }.allSatisfy { !$0.isRevealed && !$0.isFlagged }, "모든 칸 닫힘")

            // ── 2. 첫 클릭 안전 + 지뢰 배치 ────────────────
            let r = diff.rows / 2, c = diff.cols / 2
            g.reveal(r, c)
            check(g.state == .playing, "첫 클릭 후 playing")
            check(!g.grid[r][c].isMine, "첫 클릭 칸은 지뢰 아님")

            let placed = g.grid.flatMap { $0 }.filter { $0.isMine }.count
            check(placed == diff.mineCount, "실제 배치된 지뢰 수 = \(placed)")

            let neighborsSafe = offsets.allSatisfy { (dr, dc) in
                let nr = r + dr, nc = c + dc
                guard nr >= 0, nr < diff.rows, nc >= 0, nc < diff.cols else { return true }
                return !g.grid[nr][nc].isMine
            }
            check(neighborsSafe, "첫 클릭 주변 8칸도 안전")

            let revealed1 = g.grid.flatMap { $0 }.filter { $0.isRevealed }.count
            check(revealed1 >= 9, "첫 클릭에 영역 연쇄 오픈 (\(revealed1)칸)")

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
            gw.reveal(r, c)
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
            gl.reveal(r, c)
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

        // ── 대전: 판 코드 (왕복 / 재현성 / 거부) ──────────
        print("\n[대전] 판 코드")
        for diff in Difficulty.allCases {
            let seed: UInt64 = 0x1234_ABCD
            let code = GameModel.makeCode(difficulty: diff, seed: seed)
            if let (pd, ps) = GameModel.parse(code: code) {
                check(pd == diff && ps == seed, "\(diff.rawValue): 코드 왕복 복원 (\(code))")
            } else {
                check(false, "\(diff.rawValue): 코드 파싱 실패 (\(code))")
            }
        }

        // startVersus 재현성: 같은 시드 → 같은 보드 + 같은 시작 칸 (안전칸도 시드로 결정)
        let v1 = GameModel(); v1.difficulty = .intermediate; v1.startVersus(seed: 0xBEEF)
        let v2 = GameModel(); v2.difficulty = .intermediate; v2.startVersus(seed: 0xBEEF)
        check(layout(v1) == layout(v2), "대전: 같은 시드 → 동일 배치")
        let rev1 = v1.grid.flatMap { $0 }.map { $0.isRevealed }
        let rev2 = v2.grid.flatMap { $0 }.map { $0.isRevealed }
        check(rev1 == rev2, "대전: 같은 시드 → 동일 시작(열린) 칸")
        check(v1.mode == .versus, "대전: 모드 versus")
        check(v1.state == .ready, "대전: 첫 행동 전 ready (타이머 멈춤)")
        check(v1.grid.flatMap { $0 }.contains { $0.isRevealed }, "대전: 시작 시 안전 영역 자동 오픈")
        check(v1.grid.flatMap { $0 }.filter { $0.isRevealed }.allSatisfy { !$0.isMine }, "대전: 열린 칸은 모두 안전")
        check(layout(v1).filter { $0 }.count == Difficulty.intermediate.mineCount, "대전: 지뢰 수 = 40")

        // boardCode → loadVersus 로 같은 판 복원
        let vc = GameModel(); vc.difficulty = .expert; vc.startVersus(seed: 0xC0FFEE)
        if let code = vc.boardCode {
            let v3 = GameModel()
            check(v3.loadVersus(code: code), "boardCode 로 불러오기 성공 (\(code))")
            check(v3.difficulty == .expert, "불러온 난이도 일치")
            check(layout(v3) == layout(vc), "boardCode 로 불러온 판이 원본과 동일")
        } else {
            check(false, "boardCode 생성 실패")
        }

        // 입력 정규화 / 잘못된 코드 거부
        check(GameModel.parse(code: "i 3f8a2c") != nil, "소문자/공백 코드도 허용")
        check(GameModel.parse(code: "") == nil, "빈 코드 거부")
        check(GameModel.parse(code: "Z-123") == nil, "알 수 없는 난이도 글자 거부")
        check(GameModel.parse(code: "I-") == nil, "시드 없는 코드 거부")

        // 대전 카운트다운 시작점: ready → beginVersusPlay → playing
        let vp = GameModel(); vp.difficulty = .beginner; vp.startVersus(seed: 0xABC)
        check(vp.state == .ready, "대전: 시작 전 ready (카운트다운 대기)")
        check(vp.elapsed == 0, "대전: 시작 전 경과 0")
        vp.beginVersusPlay()
        check(vp.state == .playing, "대전: beginVersusPlay → playing")

        // 최고급 난이도
        print("\n[최고급] 18×40 초대형")
        check(Difficulty.ultimate.rows == 18 && Difficulty.ultimate.cols == 40, "최고급 = 18×40")
        check(Difficulty.ultimate.mineCount == 180, "최고급 지뢰 = 180")
        check(Difficulty.ultimate.prefersLandscape, "최고급은 가로 선호")
        check(GameModel.parse(code: "U-1Z")?.0 == .ultimate, "최고급 코드(U) 파싱")

        print("\n──────────────────────────────")
        print("결과: \(pass) PASS / \(fail) FAIL")
        exit(fail == 0 ? 0 : 1)
    }
}
