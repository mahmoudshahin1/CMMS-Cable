import { supabase } from '../api/supabase'

// Names of the people behind ids on the page. The staff list itself stays hidden,
// so the names come from a call that answers only for the ids it is given.
export type Person = { id: string; full_name: string; role: string }
const known = new Map<string, Person>()

export async function fetchPeople(ids: (string | null | undefined)[]): Promise<Record<string, Person>> {
  const wanted = [...new Set(ids.filter((x): x is string => Boolean(x)))]
  const missing = wanted.filter((id) => !known.has(id))
  // The call answers for five hundred at a time.
  for (let i = 0; supabase && i < missing.length; i += 500) {
    const { data } = await supabase.rpc('rpc_people_names', { p_ids: missing.slice(i, i + 500) })
    for (const p of (data ?? []) as Person[]) known.set(p.id, p)
  }
  return Object.fromEntries(wanted.filter((id) => known.has(id)).map((id) => [id, known.get(id)!]))
}
export async function fetchNames(ids: (string | null | undefined)[]): Promise<Record<string, string>> {
  return Object.fromEntries(Object.entries(await fetchPeople(ids)).map(([id, p]) => [id, p.full_name]))
}
