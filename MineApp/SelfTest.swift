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
