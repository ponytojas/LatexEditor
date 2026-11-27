// Recognition stays independent of a host's command suggestion catalog.
enum CommandCatalog {
    static let reference = [
        "ref", "pageref", "eqref", "autoref", "nameref", "cref", "Cref", "vref", "Vref"
    ]
    static let citation = [
        "cite", "citep", "citet", "citealt", "citealp", "citeauthor", "citeyear",
        "parencite", "textcite", "autocite", "footcite", "smartcite", "supercite"
    ]
    static let referenceSet = Set(reference)
    static let citationSet = Set(citation)
}
