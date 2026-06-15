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

        print("\n──────────────────────────────")
        print("결과: \(pass) PASS / \(fail) FAIL")
        exit(fail == 0 ? 0 : 1)
    }
}
