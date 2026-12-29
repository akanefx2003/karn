create table if not exists public.avatars (
  k text primary key,
  img text not null check (length(img) < 40000
    and (img ~ '^([0-7]|h[0-3]|[gp][0-9]{1,3}|[0-9]{1,7}-[0-9]{1,3})$' or img like 'data:image/jpeg;base64,%'))
);
alter table public.avatars drop constraint if exists avatars_img_check;
alter table public.avatars add constraint avatars_img_check check (length(img) < 40000
  and (img ~ '^([0-7]|h[0-3]|[gp][0-9]{1,3}|[0-9]{1,7}-[0-9]{1,3})$' or img like 'data:image/jpeg;base64,%'));
alter table public.avatars enable row level security;
revoke all on public.avatars from anon, authenticated;

create or replace function public.choisir_avatar(jeton text, image text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.carnets
    where clients @> jsonb_build_array(jsonb_build_object('k', jeton))) then
    raise exception 'INCONNU';
  end if;
  -- plus de photos personnelles côté client
  if image like 'data:%' then
    raise exception 'INTERDIT';
  end if;
  -- total payé nécessaire : 0 = gratuit, 1 = premium, sinon le montant écrit dans le code
  if (select coalesce(sum(-(l->>'m')::numeric), 0) from public.carnets c,
      jsonb_array_elements(c.clients) x,
      jsonb_array_elements(coalesce(x->'h','[]'::jsonb)) l
      where x->>'k' = jeton and (l->>'m')::numeric < 0)
    < case when image ~ '^[0-9]+-' then split_part(image,'-',1)::numeric
           when image ~ '^[hp]' then 1 else 0 end then
    raise exception 'VERROUILLE';
  end if;
  insert into public.avatars values (jeton, image)
    on conflict (k) do update set img = excluded.img;
end $$;

create or replace function public.avatars(jetons text[])
returns table (k text, img text)
language sql stable security definer set search_path = '' as $$
  select a.k, a.img from public.avatars a where a.k = any(jetons)
$$;

revoke execute on function public.choisir_avatar(text,text), public.avatars(text[]) from public;
grant execute on function public.choisir_avatar(text,text), public.avatars(text[]) to anon, authenticated;
