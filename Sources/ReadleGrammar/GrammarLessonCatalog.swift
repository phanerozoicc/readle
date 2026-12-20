import ReadleModel
import ReadleDesign

/// One built-in example sentence of a grammar point.
struct LessonExample: Sendable, Equatable, Hashable {
    let sentence: String
    let translation: String
}

/// One small multiple-choice question. `correctIndex` names the right option of `options`.
struct GrammarExercise: Sendable, Equatable, Hashable {
    let prompt: String
    let options: [String]
    let correctIndex: Int
    /// Why the right answer is right, shown once the learner has answered.
    let explanation: String
}

/// The two-minute micro-lesson of one node of `GrammarMap`.
struct GrammarLesson: Sendable, Equatable, Hashable, Identifiable {
    let node: GrammarNode
    /// The plain definition.
    let definition: String
    /// Three built-in sentences. Sentences from the learner's own articles take their place on screen.
    let examples: [LessonExample]
    let exercise: GrammarExercise

    var id: String { node.id }
}

/// The lesson text of every grammar node, keyed by `GrammarNode.id`.
enum GrammarLessonCatalog {
    /// Every node of the map in map order, each with its lesson.
    static let all: [GrammarLesson] = GrammarMap.nodes.compactMap { node in
        texts[node.id].map {
            GrammarLesson(node: node, definition: $0.definition, examples: $0.examples, exercise: $0.exercise)
        }
    }

    static func lessons(in layer: GrammarLayer) -> [GrammarLesson] {
        all.filter { $0.node.layer == layer }
    }

    private struct Text {
        let definition: String
        let examples: [LessonExample]
        let exercise: GrammarExercise
    }

    private static func example(_ sentence: String, _ translation: String) -> LessonExample {
        LessonExample(sentence: sentence, translation: translation)
    }

    private static func quiz(_ prompt: String, _ options: [String], answer: Int, because explanation: String) -> GrammarExercise {
        GrammarExercise(prompt: prompt, options: options, correctIndex: answer, explanation: explanation)
    }

    private static let texts: [String: Text] = [
        "skeleton.sv": Text(
            definition: "一句话最短的骨架：谁 + 做了什么。动作后面没有再接别的东西，句子也已经完整。",
            examples: [
                example("Birds fly.", "鸟会飞。"),
                example("The baby slept.", "宝宝睡着了。"),
                example("The rain stopped.", "雨停了。"),
            ],
            exercise: quiz(
                "下面哪一句只有“谁 + 做了什么”，动作后面没有再接别的东西？",
                ["The rain stopped the game.", "The rain stopped.", "The soup is hot."],
                answer: 1,
                because: "The rain stopped 到 stopped 就完整了：雨（谁）停了（做了什么）。The rain stopped the game 多了 the game；The soup is hot 讲的是“是什么样”。"
            )
        ),
        "skeleton.svo": Text(
            definition: "最常见的骨架：谁 + 做了什么 + 对谁或什么。先找到动作，动作后面接的东西就是宾语。",
            examples: [
                example("Scientists made a battery.", "科学家制造了一种电池。"),
                example("She reads books.", "她读书。"),
                example("The dog wants food.", "这只狗想要食物。"),
            ],
            exercise: quiz(
                "I love noodles. 这句话里的宾语（动作涉及的东西）是哪个？",
                ["love", "noodles", "I"],
                answer: 1,
                because: "I 是谁，love 是做了什么，love 后面的 noodles 就是爱的对象，也就是宾语。"
            )
        ),
        "skeleton.svp": Text(
            definition: "谁 + 是什么样。中间用 be 动词（is、am、are、was、were）把人和他的状态或身份连起来。后面不是动作的对象，而是“是什么、怎么样”。",
            examples: [
                example("The noodle is very thin.", "这根面条非常细。"),
                example("She is a doctor.", "她是一名医生。"),
                example("The weather was cold.", "天气很冷。"),
            ],
            exercise: quiz(
                "下面哪一句在说“谁是什么样”，而不是“谁做了什么”？",
                ["He made soup.", "The soup is hot.", "They drink soup."],
                answer: 1,
                because: "The soup is hot 用 is 把汤和“很烫”这个状态连起来，句子里没有动作，所以是主系表。"
            )
        ),
        "skeleton.svoo": Text(
            definition: "谁 + 做了什么 + 给谁 + 给的是什么。一个动作后面接两个对象，通常先说人，再说东西。",
            examples: [
                example("She gave me a book.", "她给了我一本书。"),
                example("The teacher told us a story.", "老师给我们讲了一个故事。"),
                example("My mom made me dinner.", "妈妈给我做了晚饭。"),
            ],
            exercise: quiz(
                "He sent his sister a letter. 这句话里，先出现的宾语 his sister 指的是什么？",
                ["被寄出的东西", "寄信的人", "收到信的人"],
                answer: 2,
                because: "双宾语先说人、再说东西：his sister 是收到信的人，a letter 才是被寄出的东西。"
            )
        ),
        "skeleton.svoc": Text(
            definition: "谁 + 让谁 + 变成什么样。宾语后面还要补一句说明它的状态，句子才完整，补上的部分叫宾语补足语。",
            examples: [
                example("The news made me happy.", "这个消息让我很开心。"),
                example("We call it a \"B-noodle.\"", "我们把它叫作“B-noodle”。"),
                example("She keeps the room clean.", "她让房间保持干净。"),
            ],
            exercise: quiz(
                "They painted the wall blue. 这句话里的 blue 在说明什么？",
                ["they 是什么样的人", "the wall 被漆成了什么样", "paint 这个动作发生在什么时候"],
                answer: 1,
                because: "blue 补在宾语 the wall 后面，说明墙被漆成了什么样子，所以它是宾语补足语。"
            )
        ),

        "partsOfSpeech.noun": Text(
            definition: "人、东西、地方、想法的名字。名词可以当“谁”，也可以当动作涉及的对象，前面常带 a、an、the 或数量词。",
            examples: [
                example("The doctor lives in a small town.", "这位医生住在一个小镇上。"),
                example("I have two brothers.", "我有两个兄弟。"),
                example("Water is important.", "水很重要。"),
            ],
            exercise: quiz(
                "下面哪个词是名词？",
                ["quickly", "beautiful", "hospital"],
                answer: 2,
                because: "hospital 是地方的名字，可以当“谁”或动作的对象。quickly 说明动作怎么做，beautiful 说明东西什么样。"
            )
        ),
        "partsOfSpeech.verb": Text(
            definition: "表示动作或状态的词，是一句话的中心。找到动词，就找到了“做了什么”。动词会随时态和主语变形，比如 go 变成 goes、went。",
            examples: [
                example("They walk to school.", "他们走路去上学。"),
                example("She knows the answer.", "她知道答案。"),
                example("We need more time.", "我们需要更多时间。"),
            ],
            exercise: quiz(
                "The team tested the idea. 这句话里的动词是哪个？",
                ["team", "tested", "idea"],
                answer: 1,
                because: "tested 表示团队做了什么（测试了），词尾的 -ed 还告诉我们它发生在过去，它是动词。"
            )
        ),
        "partsOfSpeech.pronoun": Text(
            definition: "代替名词的词，免得反复说同一个名字。I、you、he、she、it、we、they 常当“谁”，me、him、them 常当动作的对象。",
            examples: [
                example("Maria is a scientist. She works in Shanghai.", "玛丽亚是一位科学家。她在上海工作。"),
                example("The battery is thin. It looks like a noodle.", "这种电池很细。它看起来像一根面条。"),
                example("I like this song. Do you like it too?", "我喜欢这首歌。你也喜欢它吗？"),
            ],
            exercise: quiz(
                "The noodle is very thin, and it is soft. 这里的 it 代替的是哪个词？",
                ["thin", "noodle", "soft"],
                answer: 1,
                because: "it 代替前面提过的 the noodle，这样就不用把名字再说一遍。"
            )
        ),
        "partsOfSpeech.adjective": Text(
            definition: "说明人或东西“什么样的”词，比如大小、颜色、感受。它通常放在名词前面，或者放在 be 动词后面。",
            examples: [
                example("It is a thin, flexible battery.", "它是一种又细又柔韧的电池。"),
                example("The patient is well.", "病人身体很好。"),
                example("We saw a beautiful bird.", "我们看见了一只美丽的鸟。"),
            ],
            exercise: quiz(
                "This is a small battery. 这里的 small 在说明什么？",
                ["battery 做了什么", "this 是谁", "battery 是什么样的"],
                answer: 2,
                because: "small 说明 battery 是什么样的，它放在名词前面，是形容词。"
            )
        ),
        "partsOfSpeech.adverb": Text(
            definition: "说明动作“怎么做、什么时候、在哪里、到什么程度”的词，常由形容词加 -ly 变来。它不改变句子的核心意思，只是把动作讲得更清楚。",
            examples: [
                example("She speaks slowly.", "她说话很慢。"),
                example("The battery works well.", "这种电池运转良好。"),
                example("He always arrives early.", "他总是到得早。"),
            ],
            exercise: quiz(
                "He swims fast. 这里的 fast 在说明什么？",
                ["他在哪里游泳", "他游泳游得怎么样", "他是谁"],
                answer: 1,
                because: "fast 说明 swims 这个动作的程度：游得快。修饰动作的词是副词。"
            )
        ),
        "partsOfSpeech.preposition": Text(
            definition: "放在名词前面，说明时间、地点、方向或关系的词，比如 in、on、at、to、with。它和后面的名词一起，组成“在哪里、什么时候”这样的补充说明。",
            examples: [
                example("The magnet is inside the body.", "磁铁在身体里。"),
                example("We meet on Monday.", "我们周一见面。"),
                example("She goes to school by bus.", "她坐公交车去上学。"),
            ],
            exercise: quiz(
                "The book is on the table. 这里的 on the table 说明了什么？",
                ["书是谁的", "书是什么样的", "书在哪里"],
                answer: 2,
                because: "on 是介词，带上 the table 一起说明书的位置。"
            )
        ),

        "tense.simplePresent": Text(
            definition: "讲习惯、事实或一般情况时用。主语是 he、she、it 这样的单数时，普通动词要加 -s 或 -es，比如 works、goes。",
            examples: [
                example("The noodle connects to the device.", "面条电池连接到设备上。"),
                example("She walks to work every day.", "她每天走路去上班。"),
                example("Water boils at 100 degrees.", "水在 100 度沸腾。"),
            ],
            exercise: quiz(
                "My sister ___ in a hospital. 空格里应该填哪个？",
                ["works", "work", "worked"],
                answer: 0,
                because: "这句话讲的是她的一般情况，用一般现在时。主语 My sister 是单数，动词要加 -s，所以是 works。"
            )
        ),
        "tense.presentContinuous": Text(
            definition: "讲此刻正在发生的事：be 动词（is、am、are）+ 动词 -ing。看到 is doing、are going，就是现在进行时。",
            examples: [
                example("The doctors are testing the battery.", "医生们正在测试这种电池。"),
                example("It is raining now.", "现在正在下雨。"),
                example("I am reading a good story.", "我正在读一个好故事。"),
            ],
            exercise: quiz(
                "下面哪一句表示“此刻正在做”？",
                ["She cooked dinner.", "She is cooking dinner.", "She cooks dinner every day."],
                answer: 1,
                because: "is cooking 是 be 动词 + -ing，说明做饭这件事正在进行。"
            )
        ),
        "tense.simplePast": Text(
            definition: "讲已经发生的事。规则动词加 -ed，比如 tested、walked；不规则动词要换形式，比如 made、went、saw。",
            examples: [
                example("The team tested the idea in animals.", "团队在动物身上测试了这个想法。"),
                example("We watched a movie last night.", "我们昨晚看了一场电影。"),
                example("She went home early.", "她很早就回家了。"),
            ],
            exercise: quiz(
                "Yesterday he ___ a new word. 讲昨天发生的事，空格里填哪个？",
                ["learns", "learned", "is learning"],
                answer: 1,
                because: "Yesterday 说明事情已经发生，动词要用过去式 learned。"
            )
        ),
        "tense.futureSimple": Text(
            definition: "讲还没发生、以后会发生的事：will + 动词原形，或者 be going to + 动词原形。",
            examples: [
                example("The battery will power the device for a day.", "这种电池将为设备供电一天。"),
                example("I will call you tomorrow.", "我明天会给你打电话。"),
                example("We are going to visit Shanghai.", "我们打算去上海。"),
            ],
            exercise: quiz(
                "Next week they ___ a new hospital. 讲以后的事，空格里填哪个？",
                ["opens", "opened", "will open"],
                answer: 2,
                because: "Next week 说明事情还没发生，用 will + 动词原形：will open。"
            )
        ),
        "tense.presentPerfect": Text(
            definition: "讲过去发生、和现在有关的事：have 或 has + 过去分词，比如 have developed、has tested。重点不在什么时候发生，而在现在的结果。",
            examples: [
                example("Researchers have developed a thin battery.", "研究人员已经开发出一种薄薄的电池。"),
                example("I have finished my homework.", "我已经做完了作业。"),
                example("She has seen this movie.", "她看过这部电影。"),
            ],
            exercise: quiz(
                "The team has tested the idea. 这句话想强调什么？",
                ["测试每天都会进行", "测试此刻正在进行", "测试已经做过，结果和现在有关"],
                answer: 2,
                because: "has tested 是 has + 过去分词，表示事情已经做完、结果留到现在，这就是现在完成时。"
            )
        ),

        "clause.attributive": Text(
            definition: "跟在名词后面、像形容词一样说明“哪一个”的小句子，常由 who、which、that 引导。读长句时可以先跳过它，先读主干。",
            examples: [
                example("I know the doctor who helped my father.", "我认识那位帮助过我父亲的医生。"),
                example("This is the book which I bought yesterday.", "这就是我昨天买的那本书。"),
                example("The battery that looks like a noodle is very small.", "那种看起来像面条的电池非常小。"),
            ],
            exercise: quiz(
                "She has a phone that takes great photos. that takes great photos 在说明哪个词？",
                ["phone", "she", "photos"],
                answer: 0,
                because: "that takes great photos 跟在 phone 后面，说明是“哪一种手机”，所以它是定语从句。"
            )
        ),
        "clause.adverbial": Text(
            definition: "说明“什么时候、为什么、在哪里、在什么条件下”的小句子，由 when、because、if、after 这样的词引导，给主句补充背景。",
            examples: [
                example("I stayed home because it rained.", "因为下雨，我待在家里。"),
                example("Call me when you arrive.", "你到了就给我打电话。"),
                example("When the patient swallows it, the battery starts to work.", "当病人吞下它时，电池就开始工作。"),
            ],
            exercise: quiz(
                "We stayed inside because the storm was strong. because 引导的小句子在说明什么？",
                ["待在屋里的原因", "待在屋里的时间", "谁待在屋里"],
                answer: 0,
                because: "because the storm was strong 解释了为什么待在屋里。说明原因的小句子是状语从句。"
            )
        ),
        "clause.noun": Text(
            definition: "把一整句话当作“知道、说、认为”的对象。I think that...、She said that... 里 that 后面的部分，就是一个当作宾语用的小句子。",
            examples: [
                example("Scientists believe that the idea is safe.", "科学家认为这个想法是安全的。"),
                example("She said that she was tired.", "她说她累了。"),
                example("I know where he lives.", "我知道他住在哪里。"),
            ],
            exercise: quiz(
                "The doctor says that the battery is safe. 这里的宾语是哪个部分？",
                ["the battery", "that the battery is safe 这一整句", "safe"],
                answer: 1,
                because: "医生说的内容是 that the battery is safe 这一整句，它被当作 says 的宾语，所以叫宾语从句。"
            )
        ),
        "clause.conditional": Text(
            definition: "讲“如果……就……”的句子，由 if 引导。前半句是条件，后半句是结果，两半可以调换顺序。",
            examples: [
                example("If you heat ice, it melts.", "如果你加热冰，它就会融化。"),
                example("If it rains tomorrow, we will stay home.", "如果明天下雨，我们就待在家里。"),
                example("You will feel better if you rest.", "如果你休息，就会感觉好一些。"),
            ],
            exercise: quiz(
                "If the battery is too big, the patient cannot swallow it. 这句话的“结果”是哪一部分？",
                ["If the battery is too big", "the battery", "the patient cannot swallow it"],
                answer: 2,
                because: "前半句 If the battery is too big 是条件，后半句 the patient cannot swallow it 是结果。"
            )
        ),

        "nonFinite.infinitive": Text(
            definition: "to + 动词原形，用来表示“要做、想做、能做”的事。它不是句子里最主要的动词，常跟在 want、need、hope 这些词后面。",
            examples: [
                example("I want to read this story.", "我想读这个故事。"),
                example("She needs to rest.", "她需要休息。"),
                example("They hope to help people.", "他们希望帮助人们。"),
            ],
            exercise: quiz(
                "We decided to leave early. to leave 在这句话里表示什么？",
                ["决定要去做的事", "已经做完的事", "此刻正在做的事"],
                answer: 0,
                because: "to leave 是不定式，跟在 decided 后面，表示“决定要去做”的事。"
            )
        ),
        "nonFinite.gerund": Text(
            definition: "动词加 -ing，当作名词来用：它可以当“谁”，也可以放在 like、enjoy、finish 这些词后面当动作的对象。",
            examples: [
                example("Reading is fun.", "阅读很有趣。"),
                example("She enjoys cooking.", "她喜欢做饭。"),
                example("Thank you for coming.", "谢谢你来了。"),
            ],
            exercise: quiz(
                "Swimming is good for your health. 这里的 Swimming 在句子里起什么作用？",
                ["表示此刻正在游泳", "说明 health 是什么样的", "当作“谁”，是句子的主语"],
                answer: 2,
                because: "Swimming 在这里不是“正在游”，而是把游泳这件事当名词用，充当句子的主语。"
            )
        ),
        "nonFinite.participle": Text(
            definition: "动词的 -ing 或 -ed 形式，用来补充说明状态。-ing 表示“主动、正在进行”，-ed 表示“被动、已经完成”。它不是句子里最主要的动词。",
            examples: [
                example("The child ran down the street, laughing.", "孩子笑着沿街跑去。"),
                example("Tested in animals, the idea looks safe.", "这个想法在动物身上测过，看起来是安全的。"),
                example("We sat by the river, watching the birds.", "我们坐在河边看鸟。"),
            ],
            exercise: quiz(
                "Excited about the news, she called her mother. 这里的 Excited 说明谁的心情？",
                ["the news", "she", "her mother"],
                answer: 1,
                because: "Excited 是 -ed 分词，放在句首说明主语 she 的心情：她感到兴奋。"
            )
        ),

        "specialPattern.question": Text(
            definition: "问问题的句子。一般疑问句把 be 动词或助动词放到句首，回答用 Yes 或 No；特殊疑问句用 what、where、who 开头。",
            examples: [
                example("Is the battery safe?", "这种电池安全吗？"),
                example("Do you like tea?", "你喜欢茶吗？"),
                example("Where does she work?", "她在哪里工作？"),
            ],
            exercise: quiz(
                "You are tired. 把它变成一般疑问句，哪个是对的？",
                ["Are you tired?", "You do tired?", "Is you tired?"],
                answer: 0,
                because: "一般疑问句要把 be 动词 are 移到句首：Are you tired? 句子里已经有 be 动词，就不需要再借 do。"
            )
        ),
        "specialPattern.negative": Text(
            definition: "说“不”的句子。有 be 动词时在后面加 not（is not、aren't）；有普通动词时用 don't 或 doesn't，动词变回原形。",
            examples: [
                example("It is not ready for people yet.", "它还不能用于人。"),
                example("She doesn't eat meat.", "她不吃肉。"),
                example("We don't have class today.", "我们今天没有课。"),
            ],
            exercise: quiz(
                "He likes coffee. 变成否定句，哪个是对的？",
                ["He doesn't likes coffee.", "He not likes coffee.", "He doesn't like coffee."],
                answer: 2,
                because: "主语 He 是单数，用 doesn't；用了 doesn't 之后，动词要变回原形 like。"
            )
        ),
        "specialPattern.modal": Text(
            definition: "can、could、should、must、may 这类词，放在动词原形前面，表示“能、应该、必须、可以”。不管主语是谁，情态动词都不变形。",
            examples: [
                example("A patient can swallow it like food.", "病人可以像吃食物一样把它吞下。"),
                example("You should rest today.", "你今天应该休息。"),
                example("We must leave now.", "我们现在必须走了。"),
            ],
            exercise: quiz(
                "She ___ swim very well. 表示“她游泳游得很好”，空格里填哪个？",
                ["cans", "is can", "can"],
                answer: 2,
                because: "can 表示能力，后面直接接动词原形 swim，而且不随主语变形。"
            )
        ),
        "specialPattern.comparative": Text(
            definition: "把两样东西放在一起比，说明“更……”。短词加 -er（thinner、faster），长词前面加 more；比较的对象用 than 连接。",
            examples: [
                example("The noodle is thinner than a string.", "这根面条比绳子还细。"),
                example("Today is warmer than yesterday.", "今天比昨天暖和。"),
                example("This book is more interesting than that one.", "这本书比那本更有意思。"),
            ],
            exercise: quiz(
                "My brother is ___ than me. 表示“我弟弟比我高”，空格里填哪个？",
                ["taller", "tall", "tallest"],
                answer: 0,
                because: "两个人作比较要用比较级：tall 加 -er 变成 taller，再用 than 连接比较的对象。"
            )
        ),
        "specialPattern.passive": Text(
            definition: "让“被作用的东西”当主语时用被动：be 动词 + 过去分词，比如 is made、was tested、is needed。重点是事情被做了，而不是谁做的。",
            examples: [
                example("The battery is made in Shanghai.", "这种电池是在上海制造的。"),
                example("The idea was tested in animals.", "这个想法在动物身上被测试过。"),
                example("Further research is needed.", "还需要进一步的研究。"),
            ],
            exercise: quiz(
                "The letter was written by Tom. 这封信是谁写的？",
                ["the letter", "看不出是谁写的", "Tom"],
                answer: 2,
                because: "被动句里，主语 the letter 是被写的东西；真正做动作的人由 by 引出，是 Tom。"
            )
        ),
        "specialPattern.parallel": Text(
            definition: "用 and、but、or、so 把两个部分连在一起：可以是两个完整的句子，也可以是同一个主语做的两个动作。连接词前后的部分要对称。",
            examples: [
                example("The team tested it in animals, but it is not ready for people yet.", "团队已经在动物身上测试过，但它还不能用于人。"),
                example("It looks like a noodle, so they call it a \"B-noodle.\"", "它看起来像一根面条，所以他们把它叫作“B-noodle”。"),
                example("You can read now, or you can rest first.", "你现在可以读，也可以先休息。"),
            ],
            exercise: quiz(
                "The noodle connects to the device and gives it power. and 在这句话里连接的是什么？",
                ["两个人", "同一个主语做的两个动作", "两样东西的名字"],
                answer: 1,
                because: "connects 和 gives 是主语 the noodle 做的两个动作，用 and 并列在一起。"
            )
        ),
    ]
}
