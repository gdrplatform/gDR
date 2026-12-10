# Fixing gDR input data — catalog

Read this when `gDRimport::validate_gdr_input()` reports findings. It is the repair
manual for `gdr_process_input_data`, kept out of the skill so the skill stays
about the job and this stays about the failures.

Written by Bartek Czech, from preparing real datasets by hand before pipeline
runs. Every entry is a mistake that actually happened.

**Three tiers, and the tier is the instruction.** A is mechanical and safe to
apply. B you perform yourself, following convention, with the user's say-so. C
is never silently changed — it is surfaced and decided by the user, because
the right answer depends on what the experiment was. Each finding carries its
tier in `fix_tier`.

## Fix catalog (finding → action)

**A. Safe mechanical — apply with `fix = TRUE`.** The validator copies the input
files to `output_dir` (new or empty, outside the input directory), repairs the
copies and validates them again. The input files are never changed. `fixes`
lists each repair, and `files$path` gives the copies to process from then on:
- `encoding` (invalid-UTF-8 CSV/TSV, the `input string N is invalid` failure) →
  re-encoded Windows-1252 → UTF-8.
- `long_format_treatment` (a treatment file laid out as per-well **rows** —
  `WellRow`/`WellColumn` + `Gnumber`/`Concentration`/`CLID` — saved as `.xlsx` or
  `.csv`) and `long_format_raw_xlsx` (long-format raw readouts in `.xlsx`) → saved
  as tab-separated `.tsv`, the only format the loader reads long tables from. Values
  are copied as text, as written. Native long `.tsv` files are left as they are.
- `templates` (manifest `Treatment` refs that differ from a template file only by
  leading/trailing spaces or the extension) → the reference in the manifest copy is
  rewritten to the file name. Refs to files that are not there are tier C.
- `filename_whitespace` (file names starting or ending with a space) → the copy is
  renamed and the manifest reference to it updated.
- `sheet_naming` (`Gnumber_1`/`Concentration_1`) → sheets renamed to
  `Gnumber`/`Concentration`, unless the file already has a sheet with that name.
- `border_placeholder` (treatment template cells holding `n/a`/`-99` where the plate
  border / unused wells must be **empty**) → cleared to empty. Those sentinels pass the
  loader but leak into annotation (e.g. a spurious `n/a` drug, a `-99` concentration).
  Only exact `n/a` (any case) and `-99` are removed; real data cells are untouched.
  Only the repaired cells change, so well positions do not shift.

**B. Prep steps — you perform them, following conventions, with confirmation, on copies of the files:**
- `stage` with type `pre_d300` (only `.tdd` + raw, no templates) → `gDRimport::import_D300(<tdd>, dest, day0=TRUE)`
  to generate `trt_P*.xlsx` (+ `trt_day0.xlsx`). One `.tdd` per call if there are several.
- Raw readout is one XLSX holding **many plates** (e.g. Spark day7) → split into one CSV per
  plate in Tecan format; the plate id is in the header (cell A). Day0 is usually 1 plate/file.
- **Placeholder/virtual barcodes** (e.g. `V-2026-05-07 …`) → replace with sensible names
  (e.g. `MGH358.1_p1`) in all occurrences within each CSV (header line, `Plate Barcode` line,
  and any virtual-barcode log line).
- **Missing `Manifest.xlsx`** → build it: columns `Barcode`, `Duration` (0 for day0, e.g.
  168 for 7-day), `Treatment` (the `trt_*.xlsx` name, mapped 1:1 per plate), `CLID`
  (cell-line id/name; leave blank if a CLID sheet lives in the template).
- `file_format` (`.numbers` file) → convert/re-export to `.xlsx` (Apple Numbers export);
  confirm content.

**C. Judgment calls — surface, don't silently change:**
- Missing plates/templates, `barcode_coverage` mismatches, `plate_outliers`,
  `flat_plates`, `duplicate_wells`, `mixed_instruments`, `empty_files`, non-numeric
  `Duration` (`duration`), `readout_values`/`negative_readouts`/`zero_readouts`/
  `background`/`well_count`, PRISM level/column problems, MAE validation failures.
  Explain the issue and ask.
- `plate_barcode` (a raw plate read without a barcode) → the detail names the file and
  plate and says what happened: the plate was skipped, or it got a barcode from the
  Background section that the manifest confirms (INFO). Ask for the barcode; never
  invent one.
- `control_wells` (FAIL: a cell line and Duration have treated wells but no control well
  on any plate; gDR finds controls only by the untreated tag `vehicle`/`untreated` in the
  first drug column) → nothing can be normalised for that group: the values come out NA,
  or processing stops with an error that points elsewhere. Controls on another plate of
  the same cell line and Duration are enough. The detail names the group and its plates.
  Ask the user which wells are the controls, or whether they are missing from the export.
  A background drug in the second drug column of every well is fine.
- `zero_dose_drug` (FAIL: a drug whose every well is at concentration 0) → usually controls
  written as a drug id instead of the untreated tag; processing stops on it. Ask the user,
  then tag those wells `vehicle` in a copy. A real drug with a few wells at 0 is not
  flagged; do not retag wells from concentration 0 alone, it can be a real zero-dose arm.
- `combo_degenerate` (INFO: a template has a second drug — a `Concentration_2` sheet —
  but Drug2 is held at a single fixed dose, ≤1 distinct non-zero value) → the
  combination experiment is still built, but with one non-zero Drug2 dose there is
  no synergy surface to describe, so the isobologram and matrix are **degenerate
  rather than absent**. `load_data` passes either way, so this is the check that
  catches a Drug2 gradient flattened to `{0,1}` during prep. Not auto-fixable (the
  gradient can't be reconstructed) — tell the user which templates lost their
  gradient and confirm whether combo results were expected.
- `gnumber_format` (a drug id that looks like a Gnumber but won't normalize to
  `^G[0-9]{8}$`) → fix the id, don't strip the batch. Drop only the malformed part (e.g.
  the leading dash in `G-00000002.15-4` → `G00000002.15-4`); leave the salt/batch suffix
  in place, `gDRutils::remove_drug_batch` removes it at load time. Confirm the intended id.
- `clid_format` (stray whitespace in a CLID) → trim leading/trailing spaces and any space
  inside a `CL…` id in the manifest (and any template CLID sheet), then re-validate.

Always report a short summary of what was fixed (and where the repaired copies are) vs.
what needs the user's decision.

## Checks the validator runs

- **Structure** — file classification (incl. long-format treatment/raw detection),
  manifest OK, referenced templates supplied, empty (0-byte) files, filename whitespace.
- **Import (authoritative)** — `gDRimport::load_data`; any `stop()` is a FAIL, with
  its `status_code` when gDRimport has one. Corrections the loader made on its own
  (e.g. the case of untreated tags) are listed as `import_corrections`.
- **Consistency** — barcode coverage manifest↔raw, raw plates without a barcode,
  duplicate Barcode+Well, mixed raw instruments, Duration labels that do not fit the
  readouts of the control wells.
- **Controls** — every cell line and Duration with treated wells has control wells
  (`control_wells`), and no drug appears only at concentration 0 (`zero_dose_drug`).
- **Identifier formats** — Gnumber/CLID look-alikes that pass `load_data` silently but
  break annotation: a drug id shaped like a Gnumber that doesn't reduce to canonical
  `^G[0-9]{8}$` after `remove_drug_batch` (e.g. `G-00000002.15-4`, blocked by the leading
  dash), and CLID values with stray whitespace (leading/trailing, or a space inside a
  `CL…` id that splits one line in two — checked only with
  `id_patterns = list(cellline = "^CL[0-9]+")`). Drug/cell **names** are never flagged.
- **Border placeholders** — treatment templates must use empty cells for the plate
  border / unused wells; `n/a`/`-99` sentinels there are flagged (and cleared with
  `fix = TRUE`) before they leak into drug/concentration annotation.
- **Degenerate combinations** — a template with a `Concentration_2` sheet whose
  Drug2 sits at a single fixed dose (≤1 distinct non-zero value). It imports
  cleanly and the combination is built, but without a Drug2 gradient. Catches a
  gradient flattened to `{0,1}`.
- **Outliers/anomalies** — negative/zero readouts, background ≥ signal, flat plates,
  unusual well counts, per-plate median outliers (robust MAD, scored only within the
  same Duration + cell line so day-0 baselines and slower/faster cell lines aren't
  falsely flagged; INFO "not checked" when no such group has 4 or more plates).
- **Encoding** — invalid-UTF-8 CSV/TSV.
- **PRISM** — `ModelID/CCLEName/OncotreeLineage` in Model.csv; LEVEL 5 vs 6 detection,
  with the column synonyms the PRISM converter accepts.
- **MAE** — `gDRutils::validate_MAE`.
- **D300** — `.tdd` files without templates (type `pre_d300`): the templates have to be
  generated with `import_D300()` first.

## Conventions — do NOT flag or "fix" these

Acceptable in gDR input (leave them exactly as the experimenter provided):
- **Drug names instead of G-numbers** (Abema, GDC-4198, Palbo).
- **Cell line names instead of CLIDs** ("358.1 Naive") — never force-map to CLIDs.
- **All treatment files mapped 1:1 to plates**, even if layouts are identical.
- Empty **border cells** in treatment xlsx are the correct convention (not `n/a`/`-99`).

When building a manifest or splitting plates, **ask** for anything you can't derive
mechanically (dataset name, drug names, cell-line assignment) rather than guessing.

## `concentration_not_numeric` — tier C

A Concentration sheet holding something that is not a number (`high`, `n.d.`,
a stray note). gDR reads the sheet numerically, so the cell becomes `NA` and
that well is dropped — `load_data` passes and nothing downstream complains.

Not auto-fixable: only the experimenter knows what dose was intended. Show
them the file, the sheet and the offending values, and ask.

## `duration_plausibility` — tier C

A cell line missing a Duration its peers all have, or reading lower at a
longer Duration. Both are the shape a mislabelled `Duration` leaves, and
`Duration` is what GR normalisation keys on — so the consequence is GR values
that are wrong while everything else looks fine.

Never auto-fixed: only the experimenter knows which plate was which. Show them
the cell line and the Durations involved, and ask.

## A note on repaired copies

`fix = TRUE` never changes the input files: the repairs are made on copies in
`output_dir`. The inputs are usually the user's uploads, so say what you are
about to change before you change it, tell them where the copies are
afterwards, and process the copies.
