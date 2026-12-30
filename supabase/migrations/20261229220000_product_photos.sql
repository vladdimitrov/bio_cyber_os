-- Nullable fields preserve existing rows and old client compatibility.
alter table public.ingredients add column if not exists image_url text, add column if not exists photo_path text;
alter table public.supplements add column if not exists image_url text, add column if not exists photo_path text;
alter table public.medications add column if not exists image_url text, add column if not exists photo_path text;
alter table public.recipes add column if not exists image_url text, add column if not exists photo_path text;

-- Personal images must not be public; users access only their own folder.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('product-photos', 'product-photos', false, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = false, file_size_limit = 5242880,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "Product photos owner read" on storage.objects;
create policy "Product photos owner read" on storage.objects for select to authenticated
using (bucket_id = 'product-photos' and (storage.foldername(name))[1] = (select auth.uid())::text);
drop policy if exists "Product photos owner upload" on storage.objects;
create policy "Product photos owner upload" on storage.objects for insert to authenticated
with check (bucket_id = 'product-photos' and (storage.foldername(name))[1] = (select auth.uid())::text);
drop policy if exists "Product photos owner delete" on storage.objects;
create policy "Product photos owner delete" on storage.objects for delete to authenticated
using (bucket_id = 'product-photos' and (storage.foldername(name))[1] = (select auth.uid())::text);
-- Restrictive policies also protect this bucket against any other permissive
-- storage policy already present in the project (including anonymous users).
drop policy if exists "Product photos private select guard" on storage.objects;
create policy "Product photos private select guard" on storage.objects as restrictive for select to public
using (bucket_id <> 'product-photos' or (storage.foldername(name))[1] = (select auth.uid())::text);
drop policy if exists "Product photos private insert guard" on storage.objects;
create policy "Product photos private insert guard" on storage.objects as restrictive for insert to public
with check (bucket_id <> 'product-photos' or (storage.foldername(name))[1] = (select auth.uid())::text);
drop policy if exists "Product photos private update guard" on storage.objects;
create policy "Product photos private update guard" on storage.objects as restrictive for update to public
using (bucket_id <> 'product-photos')
with check (bucket_id <> 'product-photos');
drop policy if exists "Product photos private delete guard" on storage.objects;
create policy "Product photos private delete guard" on storage.objects as restrictive for delete to public
using (bucket_id <> 'product-photos' or (storage.foldername(name))[1] = (select auth.uid())::text);
