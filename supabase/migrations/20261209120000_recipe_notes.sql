-- General notes that belong to the recipe itself, like storage or substitution tips.
-- Unlike recipe_reviews.note, they're part of the recipe's content: only its editors change them,
-- and copies and planned meals keep them.
alter table public.recipes add column notes text not null default '';

grant insert (notes) on public.recipes to authenticated;
grant update (notes) on public.recipes to authenticated;

-- Planned meals capture the notes with the rest of the recipe, and editing them advances the recipe's revision.
create or replace function private.recipe_version(r public.recipes)
returns jsonb language sql immutable set search_path = ''
as $$
    select jsonb_build_object(
        'id', r.id, 'title', r.title, 'summary', r.summary, 'minutes', r.minutes,
        'prep_minutes', r.prep_minutes, 'cook_minutes', r.cook_minutes, 'servings', r.servings,
        'tags', to_jsonb(r.tags), 'symbol', r.symbol, 'ingredients', r.ingredients, 'steps', r.steps,
        'image_path', r.image_path, 'recipe_link', r.recipe_link, 'category', r.category, 'yield_text', r.yield_text,
        'notes', r.notes);
$$;

create or replace function private.retain_household_copy(source public.recipes, target_household uuid)
returns uuid language plpgsql security definer set search_path = ''
as $$
declare copy_id uuid;
begin
    insert into public.recipes (household_id, title, summary, minutes, prep_minutes, cook_minutes, servings, tags, symbol,
        ingredients, steps, image_path, recipe_link, category, yield_text, notes, created_at)
    values (target_household, source.title, source.summary, source.minutes, source.prep_minutes, source.cook_minutes,
        source.servings, source.tags, source.symbol, source.ingredients, source.steps, source.image_path,
        source.recipe_link, source.category, source.yield_text, source.notes, source.created_at)
    returning id into copy_id;
    update public.planned_meals set recipe_id = copy_id where household_id = target_household and recipe_id = source.id;
    update public.recipe_cooks set recipe_id = copy_id where household_id = target_household and recipe_id = source.id;
    insert into public.recipe_favorites (user_id, recipe_id)
    select f.user_id, copy_id from public.recipe_favorites as f
    join public.household_members as m on m.user_id = f.user_id and m.household_id = target_household
    where f.recipe_id = source.id and f.user_id <> source.owner_id;
    insert into public.recipe_reviews (user_id, recipe_id, rating, note, updated_at)
    select v.user_id, copy_id, v.rating, v.note, v.updated_at from public.recipe_reviews as v
    join public.household_members as m on m.user_id = v.user_id and m.household_id = target_household
    where v.recipe_id = source.id and v.user_id <> source.owner_id;
    return copy_id;
end;
$$;

create or replace function private.copy_to_person(source public.recipes, person uuid)
returns public.recipes language plpgsql security definer set search_path = ''
as $$
declare copied public.recipes;
begin
    insert into public.recipes (owner_id, is_shared, title, summary, minutes, prep_minutes, cook_minutes, servings, tags,
        symbol, ingredients, steps, image_path, recipe_link, category, yield_text, notes)
    values (person, false, source.title, source.summary, source.minutes, source.prep_minutes, source.cook_minutes,
        source.servings, source.tags, source.symbol, source.ingredients, source.steps, source.image_path,
        source.recipe_link, source.category, source.yield_text, source.notes)
    returning * into copied;
    return copied;
end;
$$;
