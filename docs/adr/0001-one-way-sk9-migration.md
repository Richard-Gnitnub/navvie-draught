# Preserve historical drawings through one-way SK9 migration

Owners need to continue editing historical drawings independently of legacy software. Open Sketchboard will import a copy of the SK9 file, leave the original unchanged and save subsequent edits in a separate `.sketchboard` drawing. This avoids maintaining an SK9 writer.

## Considered options

Bidirectional SK9 exchange would let owners continue editing in historical applications. It would also require Open Sketchboard to keep writing files those applications can interpret.

## Consequences

Continued editing requires Open Sketchboard. Advise owners to keep the original SK9 separately for future recovery. Live exchange of track and artwork with Templot continues in both directions.

Every imported drawing must carry a migration report with the original filename, the SHA-256 of the unmodified SK9 bytes and the outcome. List all omissions, unsupported content, substitutions and missing resources, including affected children. Keep the report visible after editing, saving, reopening and sharing, even without the SK9.

Explain all limitations before the owner accepts partial recovery. Allow cancellation and reject unsafe input. In either case, keep the current drawing intact.

Only complete migration satisfies acceptance. Independently check editable structure, measurements, rendered output and migration reports across all 23 historical inputs, covering all 19 stored classes and their descendants. Retain the existing failure tests and add tests for incorrect source digests and hidden or lost warnings. A recovery test can pass even when migration is incomplete.

Compare each release against frozen, independently verified historical evidence. Reserve isolated legacy applications for investigating gaps or discrepancies.
