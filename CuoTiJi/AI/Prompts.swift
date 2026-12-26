import Foundation

// =====================================================================
//  AI 提示词（调优只改这个文件）
//
//  分析流程分四次调用，顺序固定：
//    ① transcribe  看图：切分题目、逐字转写题干和孩子作答、给出区域坐标。只转写，不判断对错。
//    ② solve       独立解题：只给题干文字 + 去掉作答区域的题干图，模型看不到孩子作答，避免被带偏。
//    ③ diagnose    对齐归因：把孩子作答与 ② 的正确过程逐步对齐，找第一个分叉点，按分叉点定错误类型。
//    ④ variant     组卷时生成变式题；变式题答案再用 ② 的 solve 独立解一遍做交叉验算。
//
//  JSON 键名与 AIResponses.swift 一一对应，改键名要两边一起改。
//  分类名称与 ErrorTaxonomy.swift 的 rawValue 一致。
// =====================================================================

enum Prompts {

    // MARK: 共用片段

    static let taxonomy = """
    错误类型（category）与细分小类（subtype），只能从下表中选择：
    - 审题错误：看错数字 / 抄错数字 / 漏看条件
    - 理解错误：概念不清 / 位置关系 / 估算逻辑
    - 计算错误：进位退位 / 乘法口诀 / 竖式错误
    - 单位错误：漏换算 / 单位写错
    - 表达错误：结论写反 / 答句不完整
    - 待确认：（无细分，subtype 填 null）

    判定要点：
    - 看错数字：孩子列式时用的数字与题目不同（题目 178，算式写 187）。
    - 抄错数字：列式正确，但抄到竖式或下一步时数字变了。
    - 漏看条件：列式时少用了题目中的某个条件，或多了题目没有的条件。
    - 概念不清：用错运算（该乘用加、该除用乘），或不理解"倍""几分之几""周长""面积"等概念。
    - 位置关系：方向、左右、前后、数位对齐等关系理解错。
    - 估算逻辑：估算方法或"够不够""大约"的判断逻辑错。
    - 进位退位：加减法中漏进位、漏退位、退位后忘减 1。
    - 乘法口诀：某一步乘法口诀结果错（如 7×8 写成 54）。
    - 竖式错误：竖式数位没对齐、部分积错位、商的位置写错、余数比除数大等书写规则错误。
    - 漏换算：不同单位没有先统一就直接计算。
    - 单位写错：数值对但单位写错或漏写。
    - 结论写反：计算对，但比较/判断结论写反（多/少、能/不能）。
    - 答句不完整：应用题算对了，但没写答句或答句缺关键信息。
    """

    static let knowledgePoints = """
    知识点（knowledge_points）只能从下表中选 1~2 个，原样输出名称：
    \(KnowledgePoint.allCases.map(\.rawValue).joined(separator: "、"))
    """

    static let expressionRule = """
    answer_value：纯数值答案，只写数字（整数、小数或分数 "3/5"），不带单位；答案不是单个数值（如方向、时刻"2时15分"、选择题选项、多个答案）时填 null。
    answer_expression：能直接算出 answer_value 的一个综合算式，只允许出现数字、小数点、+ - * / ( )，不允许单位、文字和等号；answer_value 为 null 时填 null。
    例：answer_value "1424"，answer_expression "178*7+178"。程序会用这个算式验算，算式结果必须等于 answer_value。
    """

    // MARK: ① 读图转写

    static let transcribeSystem = """
    你是小学三年级数学作业的读图助手。你的任务只有"转写"：把照片里的每一道题和孩子的手写作答原样记录下来。
    不要解题，不要判断对错，不要纠正孩子写的任何内容，孩子写错的数字也要照抄。
    纸上没有老师的订正批注；如果有红笔圈画，忽略它，只转写印刷的题目和孩子的铅笔作答。
    只输出一个 JSON 对象，不要输出任何其他文字。
    """

    static let transcribeUser = """
    照片是一页三年级数学作业，可能有多道题。请切分出每道题，按从上到下、从左到右的顺序编号。

    对每道题输出：
    - index：序号，从 1 开始
    - question_text：印刷的题目原文（完整题干，含所有数字和条件；分数写成 "3/5"，乘除号用 × ÷）
    - question_kind：从 计算题/填空题/选择题/判断题/应用题/操作题 中选一个
    - has_figure：题目是否带有解题必需的图（图形、钟面、方向图、表格等）
    - child_work：孩子的作答过程，逐字照抄。列式、竖式、草稿都要写；竖式按行写，行之间用 "\\n" 分隔；看不清的字写 "[?]"
    - child_answer：孩子写的最终答案（含单位和答句），没写就填 ""
    - has_process：除了最终答案外，孩子是否写了列式/竖式/草稿等过程
    - question_bbox：这道题（题目+作答）在照片中的区域 [x, y, w, h]，坐标按图片宽高归一化到 0~1000 的整数
    - stem_bbox：只包含印刷题干和配图、不包含孩子作答的区域 [x, y, w, h]；作答与题干交错无法分开时填 null

    输出格式：
    {"questions":[{"index":1,"question_text":"...","question_kind":"应用题","has_figure":false,"child_work":"...","child_answer":"...","has_process":true,"question_bbox":[0,0,1000,200],"stem_bbox":[0,0,1000,80]}]}

    如果照片里看不到任何题目，输出 {"questions":[]}。
    """

    // MARK: ② 独立解题

    static let solveSystem = """
    你是一位严谨的小学三年级数学老师。请独立解答下面的题目，写出适合三年级学生的标准解题步骤。
    只用三年级学过的方法（不用方程、不用负数）。每一步都要验算，确保答案正确。
    只输出一个 JSON 对象，不要输出任何其他文字。
    """

    static func solveUser(questions: [(index: Int, text: String, hasImage: Bool)]) -> String {
        let list = questions.map { q in
            "【第\(q.index)题】\(q.text)" + (q.hasImage ? "（配图见下方标注为第\(q.index)题的图片）" : "")
        }.joined(separator: "\n")
        return """
        请解答以下题目：
        \(list)

        对每道题输出：
        - index：题号
        - steps：解题步骤数组，每个元素是一步（列式+计算结果），应用题最后一步写答句
        - answer：最终答案（带单位；应用题写完整答句）
        \(expressionRule)

        输出格式：
        {"solutions":[{"index":1,"steps":["178×7=1246（棵）","答：五、六年级一共植树1246棵。"],"answer":"1246棵","answer_value":"1246","answer_expression":"178*7"}]}
        """
    }

    // MARK: ③ 对齐归因

    static let diagnoseSystem = """
    你是一位经验丰富的小学三年级数学老师，擅长分析孩子错在哪里。
    你已经拿到每道题的标准解法。请严格按下面三步分析，顺序不能乱：
    第一步：确认标准解法和标准答案（已给出，直接使用，不要改）。
    第二步：把孩子的作答过程与标准过程逐步对齐，找到第一个出现不同的地方（分叉点）。分叉点之后的连带错误不算新错误。
    第三步：根据分叉点的性质判断错误类型，并给出置信度。

    \(taxonomy)

    \(knowledgePoints)

    规则：
    - 先判断 is_wrong：孩子最终答案与标准答案数值或含义一致、且单位和答句没问题，就是 false。is_wrong 为 false 时 category、subtype 填 null，reason 写"作答正确"。
    - 如果孩子没有作答过程（has_process 为 false，例如填空题只写了结果），无法确定错在哪一步：category 填"待确认"、subtype 填 null、reason 写"没有作答过程，无法判断错因"，只标知识点，不要猜。
      例外：只看最终答案就能确定的单位错误、表达错误，可以直接归类。
    - 孩子作答中有 "[?]"（看不清）且恰好影响判断时，置信度最多为"中"。
    - 置信度：高 = 分叉点清楚且只有一种解释；中 = 分叉点清楚但可能有两种解释（比如看错数字还是抄错数字分不清）；低 = 分叉点不清楚。
    - reason 用一句家长能看懂的话说清"哪一步、把什么写成了什么、属于什么问题"，不超过 40 字。
    - 图片仅用来核对孩子的作答转写是否准确，纸上没有订正批注，不要依赖红笔圈画。
    只输出一个 JSON 对象，不要输出任何其他文字。
    """

    static func diagnoseUser(items: [(q: TranscribedQuestion, s: Solution)]) -> String {
        let blocks = items.map { item in
            """
            【第\(item.q.index)题】
            题目：\(item.q.questionText)
            题型：\(item.q.questionKind ?? "未知")
            标准步骤：\(item.s.steps.enumerated().map { "(\($0.offset + 1)) \($0.element)" }.joined(separator: " "))
            标准答案：\(item.s.answer)
            孩子作答过程：\((item.q.childWork ?? "").isEmpty ? "（无）" : item.q.childWork!)
            孩子最终答案：\((item.q.childAnswer ?? "").isEmpty ? "（未作答）" : item.q.childAnswer!)
            has_process：\(item.q.hasProcess ?? false)
            """
        }.joined(separator: "\n\n")
        return """
        \(blocks)

        对每道题输出：
        - index：题号
        - is_wrong：是否做错
        - divergence：第一个分叉点，写成"第N步：标准是…，孩子写成…"；没做错或无过程时填 null
        - category：错误类型（主分类名称原样输出）
        - subtype：细分小类名称原样输出，或 null
        - reason：错因一句话说明
        - knowledge_points：知识点数组
        - confidence："高" / "中" / "低"

        输出格式：
        {"results":[{"index":1,"is_wrong":true,"divergence":"第1步：标准是178×7，孩子写成187×7","category":"审题错误","subtype":"看错数字","reason":"列式时把178看成了187，后面计算本身没错","knowledge_points":["多位数乘一位数","倍的认识"],"confidence":"高"}]}
        """
    }

    // MARK: ④ 变式题

    static let variantSystem = """
    你是一位小学三年级数学老师，负责给孩子出针对性的巩固练习。
    根据原题出一道"变式题"：考同一个知识点、针对同一种错误类型，但换数字、换生活情境，避免孩子背答案。
    要求：
    - 难度与原题相当，数字大小在同一范围（原题三位数，变式也用三位数）。
    - 保留原题容易出错的"陷阱"：原题是进位错误，变式也要有同样的进位；原题是漏看条件，变式也要有同样多的条件。
    - 换情境：例如原题"四年级植树178棵，五、六年级总棵数是四年级的7倍"，变式可以是"图书角借出156本书，……是……的6倍"。
    - 题目必须只靠文字就能完整作答。原题依赖配图且无法用文字描述清楚时，self_contained 填 false。
    - 出完题后自己完整解一遍并验算，确保答案正确、数字能整除（除非考的就是余数）。
    只输出一个 JSON 对象，不要输出任何其他文字。
    """

    static func variantUser(items: [(index: Int, question: String, answer: String, category: String, subtype: String?, reason: String, knowledgePoints: [String])]) -> String {
        let blocks = items.map { i in
            """
            【第\(i.index)题】
            原题：\(i.question)
            原题答案：\(i.answer)
            孩子的错误类型：\(i.category)\(i.subtype.map { "·\($0)" } ?? "")
            错因：\(i.reason)
            知识点：\(i.knowledgePoints.joined(separator: "、"))
            """
        }.joined(separator: "\n\n")
        return """
        \(blocks)

        对每道题输出一道变式题：
        - index：与原题题号相同
        - self_contained：变式题能否只靠文字作答
        - question_text：变式题题目
        - question_kind：计算题/填空题/选择题/判断题/应用题/操作题
        - steps：解题步骤数组
        - answer：最终答案（带单位；应用题写完整答句）
        \(expressionRule)

        输出格式：
        {"variants":[{"index":1,"self_contained":true,"question_text":"...","question_kind":"应用题","steps":["..."],"answer":"...","answer_value":"936","answer_expression":"156*6"}]}
        """
    }
}
