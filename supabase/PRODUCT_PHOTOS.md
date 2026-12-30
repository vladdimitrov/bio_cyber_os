# Product photos (Cyber Clinical V2.1)

Before deploying this client, apply `supabase/migrations/20261229220000_product_photos.sql` to the project's Supabase database using the normal migration workflow (or the Dashboard SQL Editor). It creates optional image fields and a private, 5 MiB storage bucket. Existing rows remain unchanged; products without a photo show a category icon.

- Barcode imports use the product image returned by Open Food Facts, when present. Its source is shown in previews; no image is guessed from a product name.
- Camera/gallery images are uploaded only when the user saves, to their authenticated user's folder. Other users cannot sign or download these files. Existing catalog visibility and database row policies are unchanged.
- Images can be replaced or removed in the editor. If a database write fails after an upload, the client attempts cleanup; replacing/removing an existing private photo cleans up the old object on a successful write.
- No existing catalog rows are rewritten or bulk-enriched, and the migration does not fetch files. Existing records can be edited to add a photo. Owner files may remain if cleanup fails; the project administrator can audit orphaned objects against the four tables.

Test the migration in staging first, then verify both a barcode product with a catalog photo and an uploaded personal photo. Verify access from a second account is denied, and test camera/gallery permissions on Android/iOS.

## Generated food illustrations

The two bundled 4×4 image atlases provide 32 AI-generated generic food illustrations. Exact Bulgarian/English names are mapped in the client. A real or private photo takes priority; branded/barcoded items, unmatched food names, recipes, drugs and supplements are never assigned a generated image. Illustrations have a source tooltip on the thumbnail (long-press or hover) rather than a persistent badge, and are not written to the database.
