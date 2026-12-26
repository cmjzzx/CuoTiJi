import Foundation

/// 精确有理数，避免浮点误差（0.1+0.2、1/3 这类题都能精确比较）
struct Rational: Equatable, CustomStringConvertible {
    let num: Int64
    let den: Int64

    init(_ num: Int64, _ den: Int64 = 1) throws {
        guard den != 0 else { throw ExpressionEvaluator.EvalError.divisionByZero }
        let g = Rational.gcd(Swift.abs(num), Swift.abs(den))
        let sign: Int64 = den < 0 ? -1 : 1
        self.num = sign * num / max(g, 1)
        self.den = sign * den / max(g, 1)
    }

    private static func gcd(_ a: Int64, _ b: Int64) -> Int64 { b == 0 ? a : gcd(b, a % b) }

    static func + (l: Rational, r: Rational) throws -> Rational {
        let (a, o1) = l.num.multipliedReportingOverflow(by: r.den)
        let (b, o2) = r.num.multipliedReportingOverflow(by: l.den)
        let (d, o3) = l.den.multipliedReportingOverflow(by: r.den)
        let (n, o4) = a.addingReportingOverflow(b)
        if o1 || o2 || o3 || o4 { throw ExpressionEvaluator.EvalError.overflow }
        return try Rational(n, d)
    }
    static func - (l: Rational, r: Rational) throws -> Rational { try l + Rational(-r.num, r.den) }
    static func * (l: Rational, r: Rational) throws -> Rational {
        let (n, o1) = l.num.multipliedReportingOverflow(by: r.num)
        let (d, o2) = l.den.multipliedReportingOverflow(by: r.den)
        if o1 || o2 { throw ExpressionEvaluator.EvalError.overflow }
        return try Rational(n, d)
    }
    static func / (l: Rational, r: Rational) throws -> Rational {
        guard r.num != 0 else { throw ExpressionEvaluator.EvalError.divisionByZero }
        return try l * Rational(r.den, r.num)
    }

    var description: String { den == 1 ? "\(num)" : "\(num)/\(den)" }
}

/// 只支持 数字、小数、+ - * / × ÷ ( ) 的四则运算求值器。不使用 NSExpression，避免执行任意表达式。
enum ExpressionEvaluator {
    enum EvalError: Error, Equatable {
        case invalidCharacter(Character)
        case syntax
        case divisionByZero
        case overflow
    }

    private enum Token: Equatable { case number(Rational), op(Character), lparen, rparen }

    static func evaluate(_ expression: String) throws -> Rational {
        let tokens = try tokenize(expression)
        var pos = 0
        let value = try parseExpr(tokens, &pos)
        guard pos == tokens.count else { throw EvalError.syntax }
        return value
    }

    private static func tokenize(_ s: String) throws -> [Token] {
        var tokens: [Token] = []
        var chars = Array(s)
        // 全角符号统一成半角
        chars = chars.map { c in
            switch c {
            case "×", "x", "X", "＊": return "*"
            case "÷", "／": return "/"
            case "＋": return "+"
            case "－", "—", "−": return "-"
            case "（": return "("
            case "）": return ")"
            default: return c
            }
        }
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c.isWhitespace || c == "," || c == "，" { i += 1; continue }
            if c.isASCII && (c.isNumber || c == ".") {
                var j = i
                while j < chars.count, chars[j].isASCII, chars[j].isNumber || chars[j] == "." { j += 1 }
                tokens.append(.number(try parseDecimal(String(chars[i..<j]))))
                i = j
                continue
            }
            switch c {
            case "+", "-", "*", "/": tokens.append(.op(c))
            case "(": tokens.append(.lparen)
            case ")": tokens.append(.rparen)
            default: throw EvalError.invalidCharacter(c)
            }
            i += 1
        }
        return tokens
    }

    static func parseDecimal(_ s: String) throws -> Rational {
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2, let intPart = Int64(parts[0].isEmpty ? "0" : String(parts[0])) else {
            throw EvalError.syntax
        }
        if parts.count == 1 { return try Rational(intPart) }
        let frac = String(parts[1])
        guard !frac.isEmpty, frac.count <= 9, let fracValue = Int64(frac) else { throw EvalError.syntax }
        var scale: Int64 = 1
        for _ in 0..<frac.count { scale *= 10 }
        return try Rational(intPart * scale + fracValue, scale)
    }

    // expr := term (('+'|'-') term)*
    private static func parseExpr(_ t: [Token], _ pos: inout Int) throws -> Rational {
        var value = try parseTerm(t, &pos)
        while pos < t.count, case .op(let o) = t[pos], o == "+" || o == "-" {
            pos += 1
            let rhs = try parseTerm(t, &pos)
            value = o == "+" ? try value + rhs : try value - rhs
        }
        return value
    }

    // term := factor (('*'|'/') factor)*
    private static func parseTerm(_ t: [Token], _ pos: inout Int) throws -> Rational {
        var value = try parseFactor(t, &pos)
        while pos < t.count, case .op(let o) = t[pos], o == "*" || o == "/" {
            pos += 1
            let rhs = try parseFactor(t, &pos)
            value = o == "*" ? try value * rhs : try value / rhs
        }
        return value
    }

    // factor := number | '(' expr ')' | '-' factor
    private static func parseFactor(_ t: [Token], _ pos: inout Int) throws -> Rational {
        guard pos < t.count else { throw EvalError.syntax }
        switch t[pos] {
        case .number(let r):
            pos += 1
            return r
        case .lparen:
            pos += 1
            let v = try parseExpr(t, &pos)
            guard pos < t.count, t[pos] == .rparen else { throw EvalError.syntax }
            pos += 1
            return v
        case .op("-"):
            pos += 1
            return try Rational(0) - parseFactor(t, &pos)
        default:
            throw EvalError.syntax
        }
    }
}

/// 答案验算：程序算式验算 + 两次独立解答比对
enum AnswerVerifier {
    enum Outcome: Equatable {
        case verified           // 算式结果 == 声明的数值答案
        case mismatch           // 算式结果 ≠ 声明答案，答案不可信
        case notNumeric         // 非数值题，无法用程序验算
    }

    /// 解析数值答案："1424"、"1424棵"、"3/5"、"2.5元" 都能取到数值；"东北方向" 返回 nil
    static func numericValue(_ text: String?) -> Rational? {
        guard let text, !text.isEmpty else { return nil }
        if let r = try? ExpressionEvaluator.evaluate(text) { return r }
        // 去掉单位等非数字尾巴，只取开头的数字/分数/小数
        let allowed = Set("0123456789./-")
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let prefix = String(trimmed.prefix { allowed.contains($0) })
        guard !prefix.isEmpty, prefix != "-" else { return nil }
        // "2时15分" 这类复合答案后面还有数字，不能只取 2，交给文字比对
        if trimmed.dropFirst(prefix.count).contains(where: { $0.isNumber }) { return nil }
        return try? ExpressionEvaluator.evaluate(prefix)
    }

    /// 校验模型给出的算式与数值答案是否一致
    static func check(expression: String?, value: String?) -> Outcome {
        guard let expression, !expression.isEmpty, let declared = numericValue(value) else { return .notNumeric }
        guard let computed = try? ExpressionEvaluator.evaluate(expression) else { return .mismatch }
        return computed == declared ? .verified : .mismatch
    }

    /// 两个答案是否一致：能转成数值就比数值，否则比规范化后的文字
    static func answersMatch(_ a: String, valueA: String?, _ b: String, valueB: String?) -> Bool {
        if let x = numericValue(valueA) ?? numericValue(a), let y = numericValue(valueB) ?? numericValue(b) {
            return x == y
        }
        return normalize(a) == normalize(b)
    }

    static func normalize(_ s: String) -> String {
        var t = s
        for junk in ["答：", "答:", "答", " ", "　", "。", "，", ",", "：", ":"] {
            t = t.replacingOccurrences(of: junk, with: "")
        }
        return t.lowercased()
    }
}
