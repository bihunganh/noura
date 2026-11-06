# Source-v2 structured candidate-key binding

This is a **contract-only** 4C5 amendment. The closed source-selection v2
schema already requires `candidate_binding.candidate_id`, `candidate_number`,
`proposed_key`, `candidate_identity`, candidate document digest and review
identity. Its key policy is `starter-v1-<candidate_id>`. No new field, schema
version or accepted-evidence migration is needed. The validator now compares
the structured proposed key directly with the structured candidate ID,
retaining number, batch, group, bilingual identity, digest, review and
cross-entry uniqueness checks. Owner rationale remains review prose and is
never parsed for a key.

When `proposed_key` is absent, `binding.proposed_key_missing` points to the
existing `/sources/N/entries/M/candidate_binding` object before the closed
schema also rejects the document. A present but wrong key retains
`binding.proposed_key_mismatch` at `/proposed_key`; duplicate keys retain
`binding.duplicate_proposed_key`. All paths identify existing submitted
nodes. The accepted c41-c50 candidate/source ledgers remain byte-identical,
and their ten existing structured keys still match. The production CLI
returns `CONTRACT VALID` for that unchanged accepted batch.

## Pending proof and remaining production boundary

TEST ONLY CLI fixtures cover pending c51-c60 entries, changed rationale
wording, absent/wrong/duplicate key, wrong number, candidate ID and bilingual
identity, and unchanged accepted c41-c50. They exercise the production CLI,
not just a local helper.

For a separate **ephemeral** evidence check, a pending c56 entry used the
committed batch-02 candidate identity, screened SR Legacy FDC **175047**
(`Pancakes, buttermilk, prepared from recipe`), the verified archive byte
size/SHA-256 and four archived nutrient/food-nutrient row-ID pairs. It reused
the already recorded USDA public-domain license finding for that same pinned
archive. Preparation and edible basis were `acceptable_unspecified`; topping,
formula and cooking fat remained risks; both source and document reviews were
pending. No nutrient amount or serving was present. The CLI returned
`CONTRACT VALID` when the unchanged c56 candidate object was supplied alone
as a temporary candidate-document projection. **Neither temporary document
was committed.** This validates the v2 representation, not the proposed
source's suitability or owner acceptance.

Against the **actual committed ten-candidate ledger**, the same c56 entry
bound to that ledger's exact SHA-256 produced only nine
`binding.source_missing` diagnostics, for c51-c55, c57-c60; it produced no
c56 binding or evidence diagnostic. The validator requires source entries for
every supplied candidate. Thus there are **zero complete production batch-02
source-v2 proposals**. The eight governed-recipe routes still need real
versioned internal recipe identities, evidence hashes and license reviews;
their ingredient pins and measured cooked yields remain unresolved. The c58
generic lead still needs explicit salt/wash and edible-scope review, and c56
still needs source review of topping, formula and cooking-fat uncertainty.
No source review, recipe, nutrient quantity, portion or manifest item is
accepted by this amendment.
