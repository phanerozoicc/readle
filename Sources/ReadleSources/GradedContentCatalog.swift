import Foundation

public enum GradedTopic: String, Hashable, CaseIterable, Sendable {
    case science, nature, travel, work, dailyLife, health

    public var displayName: String {
        switch self {
        case .science: "科学"
        case .nature: "自然"
        case .travel: "旅行"
        case .work: "工作"
        case .dailyLife: "日常生活"
        case .health: "健康"
        }
    }
}

public enum GradedDifficulty: Hashable, Sendable {
    /// The plain version, written for the first stages of the learning path.
    case easier
    /// The same facts with richer vocabulary and longer sentences.
    case harder
}

public struct GradedArticle: Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let chineseTitle: String
    public let tag: GradedTopic
    public let paragraphs: [String]
    public let harderParagraphs: [String]
    /// The source line shown under a rewritten news item. Nil for original articles.
    public let attribution: String?
    public let url: URL?
    public let published: Date?

    public init(
        id: String,
        title: String,
        chineseTitle: String,
        tag: GradedTopic,
        paragraphs: [String],
        harderParagraphs: [String],
        attribution: String? = nil,
        url: URL? = nil,
        published: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.chineseTitle = chineseTitle
        self.tag = tag
        self.paragraphs = paragraphs
        self.harderParagraphs = harderParagraphs
        self.attribution = attribution
        self.url = url
        self.published = published
    }

    public func document(at difficulty: GradedDifficulty) -> SourceDocument {
        SourceDocument(
            title: title,
            url: url,
            published: published,
            paragraphs: difficulty == .easier ? paragraphs : harderParagraphs
        )
    }
}

public enum GradedContentCatalog {
    /// Short English articles that can be read before anything is configured.
    public static let articles: [GradedArticle] = [
        GradedArticle(
            id: "battery-noodle",
            title: "A Battery You Can Eat",
            chineseTitle: "一根可以吃的电池",
            tag: .science,
            paragraphs: [
                "Scientists in Shanghai made a new kind of battery. It looks like a noodle, so they call it a \"B-noodle.\"",
                "The noodle is very thin. It is only 1 millimeter wide and 5 centimeters long. A patient can swallow it like food.",
                "Inside the body, a small magnet helps the noodle find a medical device. The noodle connects to the device and gives it power for about one day.",
                "After one day, the noodle breaks down in the body. The next day, the patient swallows a new noodle. It is like eating: we do not eat once for our whole life. We eat every day.",
                "The battery is made of zinc and gold. It is flexible, so it can bend like a real noodle. It passes through the stomach and the gut, and then it is gone.",
                "Why is this idea useful? Some medical devices sit inside the body. Today, when a battery inside the body is empty, a doctor must do an operation to change it. The B-noodle could change this. The patient would just swallow a new one each day.",
                "The team tested the noodle in mice, rats, and pigs. It worked well. But it is not ready for people yet. The scientists need more tests first.",
            ],
            harderParagraphs: [
                "Researchers at Fudan University in Shanghai have developed a flexible, biodegradable zinc-gold battery that can be swallowed. Roughly one millimeter wide and five centimeters long, it is shaped like a noodle, which is why the team calls it the \"B-noodle.\" A patient can ingest it as easily as food.",
                "Once inside the body, a small magnet guides the noodle toward an implanted medical device. The battery then attaches to the device and powers it for about a day before breaking down as it passes through the gastrointestinal tract. Because each noodle is disposable, a patient would simply swallow a fresh one every morning, much as we eat every day rather than once for a lifetime.",
                "The approach could spare patients from repeated surgery. Today, when the battery of an implanted device runs out, doctors must operate to replace it. With an edible battery, no operation would be needed.",
                "The team has tested the noodle in mice, rats, and pigs, and the results were encouraging. Nevertheless, the technology is not yet ready for human use. Further safety tests are required before it can be tried in patients.",
            ],
            attribution: "来源：Science, 2026-12-17，Eating battery noodles for in-body power。https://www.science.org/doi/10.1126/science.aec8672",
            url: URL(string: "https://www.science.org/doi/10.1126/science.aec8672"),
            published: utcDate(2026, 12, 17)
        ),
        GradedArticle(
            id: "yellow-leaves",
            title: "Why Leaves Turn Yellow",
            chineseTitle: "树叶为什么会变黄",
            tag: .nature,
            paragraphs: [
                "Leaves are green in summer because they hold a green color called chlorophyll. The tree uses chlorophyll to make food from sunlight.",
                "In autumn, the days get shorter and the weather gets cooler. The tree stops making chlorophyll. Slowly, the green color goes away. Under the green, there were yellow and orange colors all the time. We could not see them before, because the green was so strong. Now we can.",
                "Why does the tree do this? Winter is cold and dark, and a leaf cannot do its job well. So the tree takes the useful parts of the leaf back into its branches. Then it lets the leaf fall. A leaf also loses a lot of water, and in winter the tree needs to keep its water.",
                "Not all leaves turn the same color. Some turn yellow, some turn orange, and some turn red. The color depends on the kind of tree and on the weather. A sunny autumn with cold nights often gives the brightest colors.",
                "Next spring, the tree grows new leaves and new green chlorophyll. The old leaves on the ground break down and feed the soil. Nothing is wasted.",
            ],
            harderParagraphs: [
                "In summer, leaves look green because they are rich in chlorophyll, the pigment that captures sunlight and turns it into food. As autumn arrives, shorter days and falling temperatures signal the tree to stop producing chlorophyll. As the green fades, yellow and orange pigments called carotenoids, which were present all along, are finally revealed. Reds and purples come from a different group of pigments that some trees build in autumn from the sugars trapped in their leaves.",
                "For a tree, dropping leaves is a way of saving water and nutrients. A broad leaf loses a great deal of moisture, and in winter the frozen ground makes water hard to replace. Before each leaf falls, the tree withdraws valuable resources such as nitrogen and stores them in its wood. Then it seals off the leaf stalk, and the leaf drifts to the ground, where it decomposes and returns what remains to the soil.",
                "The most spectacular displays tend to follow clear days and cool nights, conditions that favor the red pigments. Wet, cloudy autumns usually produce a duller show.",
            ]
        ),
        GradedArticle(
            id: "mountain-train",
            title: "A Train Through the Mountains",
            chineseTitle: "穿过山区的火车",
            tag: .travel,
            paragraphs: [
                "The train left the small station at seven in the morning. There were only six people in my car, and I had a window seat. Outside, the town was still quiet. A woman opened her shop. Two dogs slept by the door.",
                "Soon the houses ended, and the train began to climb. The road next to the tracks followed us for a while, then turned away. We were alone with the mountain.",
                "Pine trees covered the slopes. Between them, I could see small wooden houses with smoke above the roofs. Once, a river came close to the train. The water was gray-green and very fast.",
                "There were many tunnels. In a tunnel, the window became a mirror, and I saw my own face with the people behind me. Then, suddenly, there was light again, and the valley was far below us.",
                "An old man across from me was reading a newspaper. He looked up every time we came out of a tunnel. \"Beautiful, isn't it?\" he said. I said yes. He told me that he took this train every week to visit his daughter.",
                "After three hours, we reached the last station. The air was cold and clean. I drank some water, put on my jacket, and started to walk.",
            ],
            harderParagraphs: [
                "The train pulled out of the provincial capital just after dawn, and within an hour the suburbs had given way to terraced fields and scattered villages. I had booked a window seat in the second-class carriage, where the heating was too strong and the tea came in small glass jars. Outside, the landscape narrowed into a gorge, and the river that ran beside the tracks turned from brown to a startling shade of jade.",
                "The line, the conductor told me, had taken eleven years to build. It crosses the range through more than a hundred tunnels, some of them several kilometers long. Each time we entered one, the window became a mirror; each time we emerged, the valley had dropped a little further below us, until the villages looked like toys.",
                "An elderly man across the aisle was traveling to visit his daughter, a teacher in the last town on the line. He made the journey every month and no longer looked out of the window. I could not stop looking. By the time we reached the final station, where the air was thin and clean, I had filled half a notebook and understood why he still came.",
            ]
        ),
        GradedArticle(
            id: "new-job",
            title: "The First Week at a New Job",
            chineseTitle: "新工作的第一周",
            tag: .work,
            paragraphs: [
                "The first week at a new job can feel strange. You do not know where the coffee is. You do not know who to ask when something is not clear. This is normal. Nobody expects you to know everything on the first day.",
                "Here are five simple things that help.",
                "First, learn the names of the people on your team. Say each name out loud when you meet them, and write it down later. People like it when you remember their names.",
                "Second, keep a small notebook with you. Write down every new word, every password rule, and every step of a job. You will get the same information many times in the first week. Your notebook saves you from asking twice.",
                "Third, ask questions. A good question is not a sign of weakness. It shows that you want to do the job well. But try one thing first: look at your notes, or read the document again.",
                "Fourth, do not say yes to everything. If someone gives you a new task, say: \"I am working on this now. Which one is more important?\"",
                "Fifth, rest. A new job makes your brain very tired. Go to bed early.",
                "By the end of the week, the office will feel less strange. The coffee will be easy to find.",
            ],
            harderParagraphs: [
                "Starting a new job is uncomfortable in a way that few people admit. Within a single morning you go from being the person who knows how everything works to the one who cannot find the printer. The discomfort is not a sign that you have made a mistake; it is the normal cost of trading competence for growth.",
                "A few habits shorten the awkward phase. Learn names deliberately, repeating them aloud when you are introduced and writing them down afterwards. Keep a notebook and record each new term, process, and unwritten rule, because the same explanations rarely come twice and colleagues tire of repeating them. Ask questions, but ask them well: try to solve the problem on your own first, then explain what you have already attempted. And protect your attention. When a new request arrives, do not simply agree to it. Ask which of your tasks should wait.",
                "Finally, expect to be exhausted. Absorbing a new culture, new tools, and a dozen new relationships takes real energy, so sleep is part of the job. Within a month, most of what feels foreign today will feel routine.",
            ]
        ),
        GradedArticle(
            id: "sunday-morning",
            title: "Sunday Morning at Home",
            chineseTitle: "在家的星期天早晨",
            tag: .dailyLife,
            paragraphs: [
                "On Sunday, I do not set an alarm. I wake up when the room is bright. The first thing I do is open the window. The air is cool, and I can hear birds in the park across the street.",
                "I make coffee slowly. While the water gets hot, I take eggs and butter out of the fridge. I have time on Sunday, so I do not look at my phone. Instead, I watch the sky. Today there are long, thin clouds, like lines drawn with a pencil.",
                "At nine, my neighbor waters her plants on the balcony. We always say hello. She grows tomatoes in big pots, and in August she gives me some. They taste better than the tomatoes from the shop.",
                "After breakfast, I wash the dishes and open the windows wide. Then I sit at the table with a book. I read for an hour, maybe two. Sometimes I fall asleep for ten minutes. It does not matter. There is nothing I must do.",
                "Around noon, I call my mother. We talk about small things: the weather, my sister's new car, the soup she made yesterday. The call is never long, but I feel better after it.",
                "In the afternoon, real life starts again. I clean the floor and buy food for the week. But the morning was slow and quiet, and that is enough.",
            ],
            harderParagraphs: [
                "Sunday is the one morning I refuse to set an alarm. I let the light wake me, and I start by opening the window to let in the cool air and the noise of sparrows from the park opposite. There is a particular quality to that hour, before the traffic builds, when the city seems to be holding its breath.",
                "Breakfast is deliberately slow. I grind the coffee by hand, not because it tastes better, but because the ritual takes just long enough to wake me up. My phone stays in the other room, a rule I adopted after realizing that a single glance at the news could color the whole day.",
                "Around nine my neighbor appears on her balcony with a watering can. We exchange the same few words we always do. In late summer she hands tomatoes over the railing, warm from the sun and far sweeter than anything sold in a shop.",
                "By noon the spell breaks: floors to mop, groceries to buy, a list of small tasks. But I have learned to protect the morning, because it is the quietest thing in my week, and it carries me through the rest of it.",
            ]
        ),
        GradedArticle(
            id: "why-sleep",
            title: "Why Sleep Matters",
            chineseTitle: "睡眠为什么重要",
            tag: .health,
            paragraphs: [
                "Sleep is not lost time. While you sleep, your body and your brain are busy. They are getting ready for the next day.",
                "Your brain stores new things when you sleep. If you learn ten English words in the evening and then sleep well, you will remember more of them in the morning than if you stay up late. This is why studying all night before an exam usually does not work.",
                "Your body repairs itself during sleep too. Muscles grow, and small injuries heal. Your heart gets a rest, and the systems that fight illness work best when you sleep enough. People who sleep less than they need often catch more colds.",
                "Sleep also changes how you feel. After a bad night, small problems look big. After a good night, the same problems look small again.",
                "How much sleep do we need? Most adults need seven to nine hours a night. Children and teenagers need more. Here is a simple test: if you need an alarm to wake up every day, you are probably not sleeping enough.",
                "To sleep better, keep the same bedtime every day, even on weekends. Do not drink coffee late in the day. Keep your room dark and quiet. And put your phone away before you get into bed.",
            ],
            harderParagraphs: [
                "Sleep is often treated as an inconvenience, something to be trimmed when life gets busy. Yet it is during sleep that the brain consolidates memory, clearing away what is irrelevant and strengthening what matters. Students who learn material and then sleep reliably outperform those who sacrifice a night of rest for extra revision, which is one reason all-nighters tend to backfire.",
                "The body does much of its maintenance work at night as well. Growth hormone is released, tissue is repaired, and the immune system depends on adequate rest to function properly; people who habitually sleep less than they need are more susceptible to infection. Mood is equally sensitive: a single bad night is enough to make ordinary setbacks feel like disasters.",
                "Most adults need seven to nine hours, though individual needs vary. A practical test is whether you can wake without an alarm at your usual time. Regular hours, limited caffeine after midday, a dark room, and a phone kept out of reach are the simplest steps toward better sleep.",
            ]
        ),
    ]

    public static func article(id: String) -> GradedArticle? {
        articles.first { $0.id == id }
    }

    private static func utcDate(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }
}
