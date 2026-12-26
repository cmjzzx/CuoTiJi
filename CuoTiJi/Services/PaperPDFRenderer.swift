import UIKit

/// 生成 A4 试卷 PDF：学生卷（只有题目+答题空白）+ 家长版答案页（另起一页）
struct PaperPDFRenderer {
    var title = "数学错题重练"
    let page = CGRect(x: 0, y: 0, width: 595.28, height: 841.89)   // A4，单位 pt
    let margin: CGFloat = 48

    private var contentWidth: CGFloat { page.width - margin * 2 }

    func render(_ questions: [PaperQuestion], to url: URL) throws {
        let renderer = UIGraphicsPDFRenderer(bounds: page, format: {
            let f = UIGraphicsPDFRendererFormat()
            f.documentInfo = [kCGPDFContextTitle as String: title, kCGPDFContextCreator as String: "电子错题集"]
            return f
        }())
        try renderer.writePDF(to: url) { ctx in
            var cursor = Cursor(renderer: self, ctx: ctx)
            drawStudentPaper(questions, &cursor)
            cursor.newPage(footer: "家长版答案")
            drawAnswerKey(questions, &cursor)
            cursor.finish()
        }
    }

    // MARK: 学生卷

    private func drawStudentPaper(_ questions: [PaperQuestion], _ c: inout Cursor) {
        c.newPage(footer: title)
        c.drawText(title, font: .systemFont(ofSize: 22, weight: .bold), align: .center)
        c.y += 10
        c.drawText("姓名：__________    日期：____月____日    用时：______分钟",
                   font: .systemFont(ofSize: 13), align: .center)
        c.y += 8
        c.drawLine()
        c.y += 14

        for (i, q) in questions.enumerated() {
            let text = "\(i + 1). \(q.text)"
            let font = UIFont.systemFont(ofSize: 15)
            let textHeight = c.measure(text, font: font)
            var figureSize = CGSize.zero
            if let fig = q.figure {
                let maxW = contentWidth * 0.7, maxH: CGFloat = 180
                let s = min(maxW / fig.size.width, maxH / fig.size.height, 1.5)
                figureSize = CGSize(width: fig.size.width * s, height: fig.size.height * s)
            }
            let space = answerSpace(for: q.kind)
            let blockHeight = textHeight + (figureSize.height > 0 ? figureSize.height + 8 : 0) + space
            c.ensureSpace(blockHeight)

            c.drawText(text, font: font, lineSpacing: 6)
            if let fig = q.figure {
                c.y += 6
                fig.draw(in: CGRect(x: margin + 16, y: c.y, width: figureSize.width, height: figureSize.height))
                c.y += figureSize.height + 2
            }
            c.y += space
        }
    }

    /// 每题留的答题空白高度
    private func answerSpace(for kind: String) -> CGFloat {
        switch kind {
        case "应用题": return 190
        case "计算题": return 150
        case "操作题": return 160
        case "填空题", "选择题", "判断题": return 60
        default: return 150
        }
    }

    // MARK: 家长版答案

    private func drawAnswerKey(_ questions: [PaperQuestion], _ c: inout Cursor) {
        c.drawText("家长版答案", font: .systemFont(ofSize: 20, weight: .bold), align: .center)
        c.y += 6
        c.drawText("（请勿给孩子看）", font: .systemFont(ofSize: 11), color: .gray, align: .center)
        c.y += 8
        c.drawLine()
        c.y += 12

        for (i, q) in questions.enumerated() {
            let tag = [q.category.rawValue, q.subtype?.rawValue].compactMap { $0 }.joined(separator: "·")
            var lines: [(String, UIFont, UIColor)] = [
                ("\(i + 1). \(q.isVariant ? "【变式】" : "【原题】")答案：\(q.answer)", .systemFont(ofSize: 14, weight: .semibold), .black),
            ]
            if !q.steps.isEmpty {
                lines.append(("解法：" + q.steps.joined(separator: "  "), .systemFont(ofSize: 12), .darkGray))
            }
            lines.append(("针对错因：\(tag)｜\(q.reason)", .systemFont(ofSize: 12), UIColor(red: 0.8, green: 0.2, blue: 0.2, alpha: 1)))
            if q.isVariant {
                lines.append(("原题：\(q.originalQuestion)", .systemFont(ofSize: 11), .gray))
            }
            if let note = q.note {
                lines.append(("注：\(note)", .systemFont(ofSize: 11), .gray))
            }
            let height = lines.reduce(CGFloat(0)) { $0 + c.measure($1.0, font: $1.1) + 4 } + 12
            c.ensureSpace(height)
            for line in lines {
                c.drawText(line.0, font: line.1, color: line.2, lineSpacing: 3)
                c.y += 4
            }
            c.y += 12
        }
    }

    // MARK: 排版游标

    struct Cursor {
        let renderer: PaperPDFRenderer
        let ctx: UIGraphicsPDFRendererContext
        var y: CGFloat = 0
        var pageNumber = 0
        var footer = ""
        var started = false

        var bottom: CGFloat { renderer.page.height - renderer.margin - 20 }

        mutating func newPage(footer: String) {
            if started { drawFooter() }
            ctx.beginPage()
            started = true
            pageNumber += 1
            self.footer = footer
            y = renderer.margin
        }

        mutating func finish() { if started { drawFooter() } }

        mutating func ensureSpace(_ h: CGFloat) {
            // 单题比整页还高时也只换一次页，避免死循环
            if y + h > bottom && y > renderer.margin + 1 { newPage(footer: footer) }
        }

        func measure(_ text: String, font: UIFont, lineSpacing: CGFloat = 6) -> CGFloat {
            let rect = NSAttributedString(string: text, attributes: attributes(font: font, color: .black, align: .left, lineSpacing: lineSpacing))
                .boundingRect(with: CGSize(width: renderer.contentWidth, height: .greatestFiniteMagnitude),
                              options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
            return ceil(rect.height)
        }

        mutating func drawText(_ text: String, font: UIFont, color: UIColor = .black,
                               align: NSTextAlignment = .left, lineSpacing: CGFloat = 6) {
            let attr = NSAttributedString(string: text, attributes: attributes(font: font, color: color, align: align, lineSpacing: lineSpacing))
            let h = measure(text, font: font, lineSpacing: lineSpacing)
            attr.draw(with: CGRect(x: renderer.margin, y: y, width: renderer.contentWidth, height: h),
                      options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
            y += h
        }

        mutating func drawLine() {
            let path = UIBezierPath()
            path.move(to: CGPoint(x: renderer.margin, y: y))
            path.addLine(to: CGPoint(x: renderer.page.width - renderer.margin, y: y))
            UIColor.lightGray.setStroke()
            path.lineWidth = 0.8
            path.stroke()
            y += 1
        }

        private func drawFooter() {
            let text = "\(footer)  ·  第 \(pageNumber) 页"
            let attr = NSAttributedString(string: text, attributes: attributes(font: .systemFont(ofSize: 9), color: .gray, align: .center, lineSpacing: 0))
            attr.draw(in: CGRect(x: renderer.margin, y: renderer.page.height - renderer.margin + 8,
                                 width: renderer.contentWidth, height: 14))
        }

        private func attributes(font: UIFont, color: UIColor, align: NSTextAlignment, lineSpacing: CGFloat) -> [NSAttributedString.Key: Any] {
            let p = NSMutableParagraphStyle()
            p.alignment = align
            p.lineSpacing = lineSpacing
            p.lineBreakMode = .byWordWrapping
            return [.font: font, .foregroundColor: color, .paragraphStyle: p]
        }
    }
}
