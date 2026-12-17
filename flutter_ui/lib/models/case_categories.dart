/// Every case category, in picker order. The Rust core normalizes the same
/// ids (src/cases.rs `normalize_category`).
const List<(String, String)> kCaseCategories = [
  ('person', 'Person / Natal'),
  ('celebrity', 'Celebrity / Public figure'),
  ('relationship', 'Relationship / Synastry'),
  ('event', 'Event'),
  ('mundane', 'Mundane / World'),
  ('historical', 'Historical'),
  ('election', 'Electional'),
  ('investigation', 'Investigation'),
  ('family', 'Family tree'),
];

/// Categories whose primary chart is someone's birth chart.
bool isPersonLikeCategory(String? category) {
  final c = (category ?? '').trim().toLowerCase();
  return c == 'person' || c == 'celebrity';
}
