import Testing
@testable import Stenographer

struct AbbreviationsTests {
    @Test(arguments: [
        // "for example" in full
        ("What are you doing next week, for example?", "What are you doing next week, for example?"),
        ("What are you doing next week e.g.?", "What are you doing next week for example?"),
        ("What are you doing next week, e.g.?", "What are you doing next week, for example?"),
        ("For example, on Monday.", "For example, on Monday."),
        ("It is late. For example, on Monday.", "It is late. For example, on Monday."),
        ("Bring a tool, for example a hammer.", "Bring a tool, for example a hammer."),
        ("Bring a tool, for example.", "Bring a tool, for example."),
        // "etc." with commas
        ("How are you? etc. etc. What are you doing?", "How are you, etc., etc. What are you doing?"),
        ("How are you? Etc. Etc. What are you doing?", "How are you, etc., etc. What are you doing?"),
        ("Hey. etcetera, etcetera. Et cetera, etc.", "Hey, etc., etc., etc., etc."),
        ("How are you, etc., etc.?", "How are you, etc., etc.?"),
        ("Apples, pears et cetera.", "Apples, pears, etc."),
        ("Apples, pears, et cetera, and plums.", "Apples, pears, etc., and plums."),
        ("Etcetera.", "Etc."),
        // Other words stay
        ("The etcher is here.", "The etcher is here."),
        ("That is good.", "That is good."),
    ])
    func correctsAbbreviations(spoken: String, written: String) {
        #expect(Dictation.ruleCleaned(spoken) == written)
    }
}
