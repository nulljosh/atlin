import { useEffect, useMemo } from 'react'
import { useFavorites } from '../context/FavoritesContext'
import { usePlace } from '../context/PlaceContext'

const KEY = 'atlin-saved-homes'
const load = () => { try { return JSON.parse(localStorage.getItem(KEY)) || {} } catch { return {} } }

// The account keeps ids only, and the feed only knows the town on screen, so a copy of each saved
// home stays in this browser. The feed's row wins when both exist.
export function useSavedHomes() {
  const { favorites } = useFavorites()
  const { listings } = usePlace()
  const homes = useMemo(() => {
    const kept = load(), now = new Map(listings.map(l => [l.id, l]))
    return favorites.map(id => now.get(id) || kept[id]).filter(Boolean)
  }, [favorites, listings])
  useEffect(() => {
    try { localStorage.setItem(KEY, JSON.stringify(Object.fromEntries(homes.map(l => [l.id, l])))) } catch { /* full or private: Saved shows this town only */ }
  }, [homes])
  return homes
}
