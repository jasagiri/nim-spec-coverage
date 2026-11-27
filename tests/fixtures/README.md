# fixtures

`spec/` is a part of the MCP specification prose, copied unchanged from
`modelcontextprotocol/modelcontextprotocol` (commit `3778656b2e0b`, 2026-10-12), `docs/specification/<version>/`:

- `2024-11-05/index.mdx`
- `2025-06-18/basic/utilities/cancellation.mdx`
- `2025-06-18/server/utilities/pagination.mdx`
- `2025-06-18/schema.mdx`: only the first 230 lines (typedoc HTML; the whole file is 277 KB)
- `2026-07-28/server/utilities/caching.mdx`

License: the upstream `LICENSE` says the project is moving from the MIT License to Apache-2.0, with specification contributions licensed under Apache-2.0 for the new ones and MIT for those not yet relicensed. The copies are here only as test input.

`expected.tsv` is what the sentences of these files are, as the hand extraction (`extract2.py`, run on 2026-10-13 for the traceability table of mcp-nim-sdk) found them: `version file section line level how sentence`, tab separated, the same rows as the 2,788 of that run that fall in these files. It was written by that Python program, not by `spec_trace`.
