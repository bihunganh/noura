/// Dietary fiber AI density, Academy of Nutrition and Dietetics (2015).
/// https://pubmed.ncbi.nlm.nih.gov/26514720/
int fiberTargetGrams(int calories) => (14 * calories / 1000).round();
