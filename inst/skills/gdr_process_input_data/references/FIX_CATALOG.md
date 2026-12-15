# Fixing gDR input data: catalog

Read this file when `gDRimport::validate_gdr_input()` reports findings. It is the repair
manual for `gdr_process_input_data`.

The tier determines the action. Tier A repairs are mechanical and safe to apply. Tier B
repairs are performed by the agent, following the conventions below, with the agreement of
the user. Tier C findings are never changed silently: they are reported and decided by the
user, because the correct action depends on what the experiment was. Each finding carries
its tier in `fix_tier`.

## Fix catalog (finding and action)

**A. Safe mechanical repairs: apply with `fix = TRUE`.** The validator copies the input
files to `output_dir` (new or empty, outside the input directory), repairs the copies and
validates them again. The input files are never changed. `fixes` lists each repair, and
`files$path` gives the copies to process from then on:
- `encoding` (invalid-UTF-8 CSV or TSV file, the `input string N is invalid` failure):
  re-encode from Windows-1252 to UTF-8.
- `long_format_treatment` (a treatment file laid out as per-well **rows**, with
  `WellRow`/`WellColumn` and `Gnumber`/`Concentration`/`CLID`, saved as `.xlsx` or `.csv`)
  and `long_format_raw_xlsx` (long-format raw readouts in `.xlsx`): save as tab-separated
  `.tsv`, the only format from which the loader reads long tables. Values are copied as
  text, as written. Native long `.tsv` files are left as they are.
- `templates` (manifest `Treatment` references that differ from a template file only by
  leading or trailing spaces or by the extension): rewrite the reference in the manifest
  copy to the file name. References to files that are not present are tier C.
- `filename_whitespace` (file names that start or end with a space): rename the copy and
  update the manifest reference to it.
- `sheet_naming` (`Gnumber_1`/`Concentration_1`): rename the sheets to
  `Gnumber`/`Concentration`, unless the file already has a sheet with that name.
- `border_placeholder` (treatment template cells that hold `n/a` or `-99` where the plate
  border or unused wells must be **empty**): clear the cells. These sentinels pass the
  loader but leak into the annotation (for example a spurious `n/a` drug or a `-99`
  concentration). Only the exact values `n/a` (any case) and `-99` are removed; real data
  cells are not changed. Only the repaired cells change, so well positions do not shift.

**B. Preparation steps: perform them on copies of the files, following the conventions
below, after the user confirms:**
- `stage` with type `pre_d300` (only `.tdd` and raw files, no templates): generate
  `trt_P*.xlsx` (and `trt_day0.xlsx`) with
  `gDRimport::import_D300(<tdd>, dest, metadata_file = <mapping>, day0 = TRUE)`. The mapping
  file is described in the skill under **Preparing the input**. Run one `.tdd` file per
  call when there are several.
- A raw readout that is one `.xlsx` file holding **many plates** (for example every plate of
  one read): split it into one CSV file per plate in Tecan format. The plate id is in the
  header (cell A).
- **Placeholder barcodes** (a plate id that the reader generated in place of the barcode of
  the plate): replace each with the name of the plate, requested from the user (for example
  `LineA_p1`), at every occurrence in each CSV file (the header line and the
  `Plate Barcode` line).
- **Missing `Manifest.xlsx`**: build it with the columns `Barcode`, `Duration` (0 for day 0,
  for example 168 for 7 days), `Treatment` (the `trt_*.xlsx` file name, mapped 1:1 per plate)
  and `CLID` (cell line identifier or name; leave blank if a CLID sheet is in the template).
- `file_format` (`.numbers` file): convert or re-export to `.xlsx` (Apple Numbers export)
  and confirm the content.

**C. Judgment calls: report each one and do not change it without the decision of the
user:**
- Missing plates or templates, `barcode_coverage` mismatches, `plate_outliers`,
  `flat_plates`, `duplicate_wells`, `mixed_instruments`, `empty_files`, a non-numeric
  `Duration` (`duration`), `readout_values`, `negative_readouts`, `zero_readouts`,
  `background`, `well_count`, PRISM level or column problems and MAE validation failures.
  Explain the issue and ask the user.
- `plate_barcode` (a raw plate read without a barcode): the detail names the file and the
  plate and states what happened: the plate was skipped, or it received a barcode from the
  Background section that the manifest confirms (INFO). Ask the user for the barcode and
  never invent one.
- `control_wells` (FAIL: a cell line and Duration have treated wells but no control well on
  any plate; gDR finds controls only by the untreated tag `vehicle` or `untreated` in the
  first drug column): nothing can be normalized for that group, and the values are NA or
  processing stops with an error message that names a different cause. Controls on another
  plate of the same cell line and Duration are sufficient. The detail names the group and
  its plates. Ask the user which wells are the controls, or whether they are missing from
  the export. A background drug in the second drug column of every well is acceptable.
- `zero_dose_drug` (FAIL: a drug whose every well is at concentration 0): usually controls
  written as a drug id instead of the untreated tag; processing stops on it. Ask the user,
  then tag those wells `vehicle` in a copy. A real drug with a few wells at 0 is not
  flagged. Do not retag wells from concentration 0 alone, because it can be a real zero-dose
  arm.
- `combo_degenerate` (INFO: a template has a second drug, a `Concentration_2` sheet, but
  Drug2 is held at a single fixed dose, at most one distinct non-zero value): the
  combination experiment is still built, but a single non-zero Drug2 dose gives no synergy
  surface, so the isobologram and the matrix are **degenerate and not absent**. The
  `load_data` step passes in either case, so this check detects a Drug2 gradient that was
  reduced to `{0,1}` during preparation. It cannot be repaired automatically, because the
  gradient cannot be reconstructed. Tell the user which templates lost their gradient and
  confirm whether combination results were expected.
- `gnumber_format` (a drug id that has the shape of a Gnumber but does not normalize to
  `^G[0-9]{8}$`): fix the id and do not strip the batch. Drop only the malformed part (for
  example the leading dash in `G-00000002.15-4`, which gives `G00000002.15-4`) and keep the
  salt or batch suffix, which `gDRutils::remove_drug_batch` removes at load time. Confirm
  the intended id.
- `clid_format` (stray whitespace in a CLID): trim leading and trailing spaces, and a space
  inside an id that matches the `id_patterns` cell line format, in the manifest (and in any
  template CLID sheet), then validate again.
- `concentration_not_numeric` (a Concentration sheet holding a value that is not a number,
  such as `high`, `n.d.` or a stray note): gDR reads the sheet numerically, so the cell
  becomes `NA` and that well is dropped. The `load_data` step passes and nothing downstream
  reports the loss. Only the experimenter knows the intended dose: show the file, the sheet
  and the values, and ask.
- `duration_plausibility` (a cell line that lacks a Duration that its peers all have, or
  that reads lower at a longer Duration): this pattern results from a mislabeled `Duration`.
  `Duration` is the key of the GR normalization, so GR values are incorrect while the other
  values appear normal. Only the experimenter knows which plate was which: show the cell
  line and the Durations involved, and ask.

Report a short summary of the repairs made, the location of the repaired copies and the
findings that need a decision of the user.

## Checks the validator runs

- **Structure:** file classification (including detection of long-format treatment and raw
  files), manifest validity, referenced templates supplied, empty (0-byte) files and file
  name whitespace.
- **Import (authoritative):** `gDRimport::load_data`. Any `stop()` is a FAIL, with its
  `status_code` when gDRimport defines one. Corrections that the loader made on its own
  (for example the case of untreated tags) are listed as `import_corrections`.
- **Consistency:** barcode coverage between manifest and raw files, raw plates without a
  barcode, duplicate Barcode and Well pairs, mixed raw instruments, and Duration labels that
  do not fit the readouts of the control wells.
- **Controls:** every cell line and Duration with treated wells has control wells
  (`control_wells`), and no drug appears only at concentration 0 (`zero_dose_drug`).
- **Identifier formats:** Gnumber and CLID look-alikes that pass `load_data` without an error
  but break annotation. These are a drug id with the shape of a Gnumber that does not reduce
  to the canonical `^G[0-9]{8}$` after `remove_drug_batch` (for example `G-00000002.15-4`,
  blocked by the leading dash) and CLID values with stray whitespace (leading or trailing,
  or a space inside an id that splits one line in two; checked only when `id_patterns` gives
  a cell line format). Drug and cell line **names** are never flagged.
- **Border placeholders** (`border_placeholder`) and **degenerate combinations**
  (`combo_degenerate`): see the catalog above.
- **Outliers and anomalies:** negative or zero readouts, background at or above the signal,
  flat plates, unusual well counts and per-plate median outliers (robust MAD, scored only
  within the same Duration and cell line, so that day-0 baselines and slower or faster cell
  lines are not flagged incorrectly; INFO "not checked" when no such group has 4 or more
  plates).
- **Encoding:** invalid-UTF-8 CSV or TSV files.
- **PRISM:** `ModelID`, `CCLEName` and `OncotreeLineage` in Model.csv; detection of LEVEL 5
  and LEVEL 6, with the column synonyms that the PRISM converter accepts.
- **MAE:** `gDRutils::validate_MAE`.
- **D300:** `.tdd` files without templates (type `pre_d300`): the templates have to be
  generated with `import_D300()` first.

## Conventions that are not flagged or repaired

The following are acceptable in gDR input and remain exactly as the experimenter provided
them:
- **Drug names in place of drug identifiers** (DrugA, DrugB).
- **Cell line names in place of cell line identifiers** ("MCF7 parental"). Do not map them to
  identifiers that the user did not supply.
- **All treatment files mapped 1:1 to plates**, even when the layouts are identical.
- Empty **border cells** in treatment `.xlsx` files.

When building a manifest or splitting plates, ask the user for every value that cannot be
derived mechanically (dataset name, drug names, cell line assignment). Do not guess.
