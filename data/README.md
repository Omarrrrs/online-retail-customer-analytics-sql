# Data

## Source

| Item | Value |
|---|---|
| Dataset | Online Retail II (UCI Machine Learning Repository, dataset id 502) |
| Creator | Daqing Chen |
| Publisher | UCI Machine Learning Repository |
| DOI | https://doi.org/10.24432/C5CG6D |
| Landing page | https://archive.ics.uci.edu/dataset/502/online+retail+ii |
| Download | https://archive.ics.uci.edu/static/public/502/online+retail+ii.zip |
| File | `online_retail_ii.zip` (45,622,418 bytes) containing `online_retail_II.xlsx` (45,622,278 bytes) |
| SHA-256 of the zip | `572e36277c2390fbfde10664750731e0a86f55e33470d91919085f0408e67bfb` |
| Licence | Creative Commons Attribution 4.0 International (CC BY 4.0), https://creativecommons.org/licenses/by/4.0/ |
| Accessed | 10 December 2026 |

The data are real transactions of one anonymised UK-based, non-store online retailer that mainly
sells all-occasion giftware, 1 December 2009 to 9 December 2011, one row per invoice line.
Full provenance: [`docs/data_provenance.md`](../docs/data_provenance.md).

## How to obtain the full data

The source file (45 MB) is not stored in this repository. To rebuild everything:

```bash
python scripts/download_data.py   # saves data/raw/online_retail_ii.zip and verifies the SHA-256
python run_all.py                 # loads, cleans, models, analyses, validates, draws, tests
```

If the download is slow, fetch the zip manually from the link above and save it as
`data/raw/online_retail_ii.zip`; the pipeline verifies the checksum before using it.

## Folders

| Folder | In Git? | Contents |
|---|---|---|
| `data/raw/` | no | `online_retail_ii.zip` exactly as published (read-only input) |
| `data/interim/` | no | `raw.db` (SQLite landing table, rebuilt from the zip) and `warehouse.db` (staging, clean view, star schema, report tables) |
| `data/sample/` | yes | `online_retail_ii_sample.csv`, 1,000 raw rows (see below) |

## Sample extract

`data/sample/online_retail_ii_sample.csv` holds 1,000 rows drawn uniformly at random (fixed seed,
`src/make_sample.py`) from both workbook sheets. Values are as loaded, under the workbook's own
column names, with one added column, `Sheet`, naming the source sheet. Dates are written as
ISO-8601 text. The sample shows the raw structure (cancellations, missing Customer IDs,
non-product codes); it is not used by the analysis.

## Attribution (required by CC BY 4.0)

> Data: Chen, D. (2012) Online Retail II [Dataset]. UCI Machine Learning Repository.
> https://doi.org/10.24432/C5CG6D. Licensed under CC BY 4.0
> (https://creativecommons.org/licenses/by/4.0/). Changes: a random sample of 1,000 rows was
> extracted from both sheets and a `Sheet` column added (`data/sample/`); the full data were
> cleaned, transformed and aggregated for analysis (`results/`). Not endorsed by the creator or
> by the UCI Machine Learning Repository.

The licence does not cover privacy or other rights. Customer IDs in the source are anonymised
5-digit numbers; no names, addresses or other personal details are present.
