import AnkiKit
import Testing
@testable import DecksFeature

struct SearchPickerTests {
    private let tags = [
        "Marrow_ED8::Medicine::Endocrinology::18_Thyrotoxicosis_and_thyroiditis",
        "Marrow_ED8::Medicine::Endocrinology::02_Physiology_of_adrenal_cortex",
        "Marrow_ED8::Medicine::Cardiology::04_Valvular_heart_disease",
        "PYQ::NEET_PG::2022",
        "PYQ::not_in_notes",
    ]

    @Test func tagsFoldIntoSubjectSystemChapterTree() throws {
        let tree = SearchPicker.tagTree(tags)
        #expect(tree.map(\.title) == ["Marrow ED8", "PYQ"])
        let medicine = try #require(tree[0].children?.first)
        #expect(medicine.title == "Medicine")
        #expect(medicine.children?.map(\.title) == ["Cardiology", "Endocrinology"])
        let endo = try #require(medicine.children?.last)
        #expect(endo.path == "Marrow_ED8::Medicine::Endocrinology")
        // Numeric-aware ordering keeps chapters in book order.
        #expect(endo.children?.map(\.title) == ["02 Physiology of adrenal cortex", "18 Thyrotoxicosis and thyroiditis"])
        #expect(endo.children?.first?.children == nil, "leaves have no disclosure arrow")
    }

    @Test func queryOrsIncludesAndNegatesExcludes() throws {
        let tree = SearchPicker.tagTree(tags)
        let endo = try #require(tree[0].children?[0].children?[1])
        let pyq2022 = try #require(tree[1].children?.first?.children?.first)
        let notInNotes = try #require(tree[1].children?.last)
        let query = SearchPicker.query([endo: .include, pyq2022: .include, notInNotes: .exclude])
        #expect(query == "(tag:Marrow_ED8::Medicine::Endocrinology OR tag:PYQ::NEET_PG::2022) -tag:PYQ::not_in_notes")
        #expect(SearchPicker.query([endo: .include]) == "tag:Marrow_ED8::Medicine::Endocrinology")
    }

    @Test func decksSkipFilteredAndUseQuotedDeckTerms() {
        let tree = SearchPicker.deckTree([
            DeckTreeNode(id: DeckID(1), name: "MangoMedic", fullName: "MangoMedic", children: [
                DeckTreeNode(id: DeckID(2), name: "10 Endocrinology", fullName: "MangoMedic::10 Endocrinology"),
            ]),
            DeckTreeNode(id: DeckID(3), name: "Cram", fullName: "Cram", isFiltered: true),
        ])
        #expect(tree.count == 1)
        let endo = tree[0].children?.first
        #expect(endo?.searchTerm == "deck:\"MangoMedic::10 Endocrinology\"")
    }

    @Test func suggestedNameDropsNumbering() throws {
        let tree = SearchPicker.tagTree(tags)
        let thyro = try #require(tree[0].children?[0].children?[1].children?.last)
        #expect(SearchPicker.suggestedName([thyro: .include]) == "Thyrotoxicosis and thyroiditis")
        #expect(SearchPicker.suggestedName([thyro: .exclude]) == nil)
    }

    @Test func searchFindsNestedNodesByTitleOrPath() {
        let hits = SearchPicker.matches("thyro", in: SearchPicker.tagTree(tags))
        #expect(hits.map(\.title) == ["18 Thyrotoxicosis and thyroiditis"])
    }

    @Test func tagsWithSpacesAreQuoted() {
        #expect(SearchPicker.tagTerm("a b") == "\"tag:a b\"")
        #expect(SearchPicker.tagTerm("plain::tag") == "tag:plain::tag")
    }
}
