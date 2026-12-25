extension SequenceRun {
    static let texts = [
        "", "  ", "\n", "note", "a longer sentence that should wrap somewhere near the edge of a narrow image",
        "two\nlines", "字🎉 mixed", "trailing\n", "unbreakable_identifier_longer_than_a_narrow_image_is_wide",
    ]
    static let oversized = [String(repeating: "overflow ", count: 300), "e" + String(repeating: "\u{301}", count: 70_000)]
}
