import SwiftUI

/// 코인 상점에서 입힐 수 있는 아이템(레이어) 구성.
/// 지금은 모자·셔츠 두 가지만 — 추후 종류를 늘리면 여기에 필드를 더한다.
struct CharacterOutfit: Equatable {
    var hat: Bool = false
    var shirt: Bool = false
}

/// 도형만으로 그린 작고 둥근 캐릭터 (휴먼 폴 플랫 느낌).
///
/// 이미지 에셋 없이 `Canvas`로 그려서 어느 크기에서도 안 깨지고 용량이 0이다.
/// - `outfit`: 모자·셔츠를 한 겹씩 얹는 구조 → 나중에 코인 상점에서 토글만 하면 된다.
/// - `cheering`: 승리 시 만세 포즈(팔 위로 + 환호 표정 + 반짝이). 추후 애니메이션으로 연결.
struct CharacterView: View {
    var outfit: CharacterOutfit = .init()
    var cheering: Bool = false

    var body: some View {
        Canvas { ctx, size in
            CharacterRenderer.draw(in: &ctx, size: size, outfit: outfit, cheering: cheering)
        }
        // 캐릭터는 가로보다 세로로 길다(머리~발). 비율을 고정해 두면 어떤 프레임에서도 안 찌그러진다.
        .aspectRatio(90.0 / 140.0, contentMode: .fit)
    }
}

/// `CharacterView`의 실제 드로잉. 토르소 중심을 (0,0)으로 두고 디자인 좌표(원본 시안 기준)로 그린다.
private enum CharacterRenderer {

    // MARK: 색 (시안과 동일)
    static let clay      = Color(red: 0.918, green: 0.851, blue: 0.769) // 몸통 #EAD9C4
    static let clayDark  = Color(red: 0.788, green: 0.706, blue: 0.604) // 외곽선 #C9B49A
    static let eye       = Color(red: 0.169, green: 0.169, blue: 0.169) // 눈 #2B2B2B
    static let cheek     = Color(red: 0.957, green: 0.659, blue: 0.682) // 볼터치 #F4A8AE
    static let shirt     = Color(red: 0.310, green: 0.561, blue: 0.878) // 셔츠 #4F8FE0
    static let hatBody   = Color(red: 0.910, green: 0.451, blue: 0.416) // 모자 #E8736A
    static let hatBrim   = Color(red: 0.788, green: 0.322, blue: 0.290) // 모자챙 #C9524A
    static let hatPom    = Color(red: 0.984, green: 0.890, blue: 0.875) // 방울 #FBE3DF
    static let sparkle   = Color(red: 0.949, green: 0.757, blue: 0.180) // 반짝이 #F2C12E
    static let mouthOpen = Color(red: 0.478, green: 0.231, blue: 0.231) // 벌린 입 #7A3B3B

    static func draw(in ctx: inout GraphicsContext, size: CGSize, outfit: CharacterOutfit, cheering: Bool) {
        // 디자인 박스(90×140)를 프레임에 맞춰 축소하고, 원점을 토르소 중심으로 옮긴다.
        let scale = min(size.width / 90, size.height / 140)
        ctx.translateBy(x: size.width / 2, y: size.height / 2)
        ctx.scaleBy(x: scale, y: scale)

        // 바닥 그림자
        fillEllipse(&ctx, 0, 56, 26, 6, .black.opacity(0.08))

        // 다리 (어두운 외곽선 → 밝은 몸색 순서로 겹쳐 캡슐처럼 보이게)
        for (xTop, xBot) in [(-7.0, -8.0), (7.0, 8.0)] {
            line(&ctx, xTop, 22, xBot, 52, 16, clayDark)
            line(&ctx, xTop, 22, xBot, 52, 13, clay)
        }

        // 팔 — 평소엔 양옆으로 늘어뜨리고, 만세일 땐 위로 든다.
        if cheering {
            arm(&ctx, -15, -16, -30, -28, -35, -46)
            arm(&ctx,  15, -16,  30, -28,  35, -46)
        } else {
            arm(&ctx, -15, -14, -27, 2, -21, 22)
            arm(&ctx,  15, -14,  27, 2,  21, 22)
        }

        // 몸통
        let torso = Path(roundedRect: CGRect(x: -17, y: -24, width: 34, height: 48), cornerRadius: 16)
        ctx.fill(torso, with: .color(clay))
        ctx.stroke(torso, with: .color(clayDark), style: StrokeStyle(lineWidth: 2))

        // 셔츠 (몸통 위에 한 겹 + 어깨에 소매)
        if outfit.shirt {
            ctx.fill(Path(roundedRect: CGRect(x: -18, y: -12, width: 36, height: 32), cornerRadius: 13),
                     with: .color(shirt))
            fillCircle(&ctx, -15, -11, 8, shirt)
            fillCircle(&ctx,  15, -11, 8, shirt)
        }

        // 머리
        let head = Path(ellipseIn: CGRect(x: -20, y: -62, width: 40, height: 40))
        ctx.fill(head, with: .color(clay))
        ctx.stroke(head, with: .color(clayDark), style: StrokeStyle(lineWidth: 2))

        // 모자 (돔 + 챙 + 방울)
        if outfit.hat {
            var dome = Path()
            dome.move(to: pt(-19, -50))
            dome.addQuadCurve(to: pt(19, -50), control: pt(0, -88))
            dome.closeSubpath()
            ctx.fill(dome, with: .color(hatBody))
            ctx.fill(Path(roundedRect: CGRect(x: -20, y: -53, width: 40, height: 7), cornerRadius: 3),
                     with: .color(hatBrim))
            fillCircle(&ctx, 0, -69, 4, hatPom)
        }

        // 볼터치
        let cheekY: CGFloat = cheering ? -37 : -38
        let cheekR: CGFloat = cheering ? 3.4 : 3.2
        let cheekColor = cheek.opacity(cheering ? 0.6 : 0.5)
        fillCircle(&ctx, -11, cheekY, cheekR, cheekColor)
        fillCircle(&ctx,  11, cheekY, cheekR, cheekColor)

        // 눈 — 평소엔 점, 만세일 땐 웃는 ∩
        if cheering {
            quadStroke(&ctx, -9, -44, -6, -48, -3, -44, 2.2, eye)
            quadStroke(&ctx,  3, -44,  6, -48,  9, -44, 2.2, eye)
        } else {
            fillCircle(&ctx, -6, -44, 2.6, eye)
            fillCircle(&ctx,  6, -44, 2.6, eye)
        }

        // 입 — 평소엔 작은 미소, 만세일 땐 벌린 입
        if cheering {
            var mouth = Path()
            mouth.move(to: pt(-4, -36))
            mouth.addQuadCurve(to: pt(4, -36), control: pt(0, -30))
            mouth.closeSubpath()
            ctx.fill(mouth, with: .color(mouthOpen))
        } else {
            quadStroke(&ctx, -3.5, -36, 0, -33, 3.5, -36, 1.8, eye)
        }

        // 반짝이 (만세일 때만)
        if cheering {
            star(&ctx, -34, -50, 6)
            star(&ctx,  34, -46, 6)
            star(&ctx,   0, -72, 6)
        }
    }

    // MARK: 드로잉 헬퍼

    private static func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    private static func fillCircle(_ ctx: inout GraphicsContext, _ cx: CGFloat, _ cy: CGFloat,
                                   _ r: CGFloat, _ color: Color) {
        ctx.fill(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)), with: .color(color))
    }

    private static func fillEllipse(_ ctx: inout GraphicsContext, _ cx: CGFloat, _ cy: CGFloat,
                                    _ rx: CGFloat, _ ry: CGFloat, _ color: Color) {
        ctx.fill(Path(ellipseIn: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2)), with: .color(color))
    }

    private static func line(_ ctx: inout GraphicsContext, _ x1: CGFloat, _ y1: CGFloat,
                             _ x2: CGFloat, _ y2: CGFloat, _ w: CGFloat, _ color: Color) {
        var p = Path()
        p.move(to: pt(x1, y1))
        p.addLine(to: pt(x2, y2))
        ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: w, lineCap: .round))
    }

    private static func quadStroke(_ ctx: inout GraphicsContext, _ x1: CGFloat, _ y1: CGFloat,
                                   _ cx: CGFloat, _ cy: CGFloat, _ x2: CGFloat, _ y2: CGFloat,
                                   _ w: CGFloat, _ color: Color) {
        var p = Path()
        p.move(to: pt(x1, y1))
        p.addQuadCurve(to: pt(x2, y2), control: pt(cx, cy))
        ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: w, lineCap: .round))
    }

    /// 노들 팔 하나 — 어두운 외곽선(굵게) 위에 밝은 몸색(가늘게)을 겹쳐 캡슐처럼.
    private static func arm(_ ctx: inout GraphicsContext, _ x1: CGFloat, _ y1: CGFloat,
                            _ cx: CGFloat, _ cy: CGFloat, _ x2: CGFloat, _ y2: CGFloat) {
        quadStroke(&ctx, x1, y1, cx, cy, x2, y2, 14, clayDark)
        quadStroke(&ctx, x1, y1, cx, cy, x2, y2, 11, clay)
    }

    /// 4갈래 반짝이 별.
    private static func star(_ ctx: inout GraphicsContext, _ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) {
        let ir = r * 0.28
        var p = Path()
        p.move(to: pt(cx, cy - r))
        p.addLine(to: pt(cx + ir, cy - ir))
        p.addLine(to: pt(cx + r, cy))
        p.addLine(to: pt(cx + ir, cy + ir))
        p.addLine(to: pt(cx, cy + r))
        p.addLine(to: pt(cx - ir, cy + ir))
        p.addLine(to: pt(cx - r, cy))
        p.addLine(to: pt(cx - ir, cy - ir))
        p.closeSubpath()
        ctx.fill(p, with: .color(sparkle))
    }
}

#Preview("캐릭터 시안") {
    VStack(spacing: 28) {
        HStack(spacing: 24) {
            characterPreviewTile("기본", CharacterView())
            characterPreviewTile("모자", CharacterView(outfit: .init(hat: true)))
            characterPreviewTile("옷", CharacterView(outfit: .init(hat: true, shirt: true)))
            characterPreviewTile("만세", CharacterView(outfit: .init(hat: true, shirt: true), cheering: true))
        }
    }
    .padding(40)
}

@ViewBuilder private func characterPreviewTile(_ label: String, _ view: CharacterView) -> some View {
    VStack(spacing: 10) {
        ZStack {
            Circle().fill(Color.gray.opacity(0.12)).frame(width: 96, height: 96)
            view.frame(width: 72, height: 88)
        }
        Text(label).font(.system(size: 13, weight: .medium)).foregroundColor(.secondary)
    }
}
