import { Link } from 'react-router-dom'
import ListingCard from '../components/ListingCard'
import { useFavorites } from '../context/FavoritesContext'
import { useI18n } from '../i18n'
import { useSavedHomes } from '../lib/savedHomes'
import './Listings.css'

export default function Saved() {
  const { t } = useI18n()
  const { favorites } = useFavorites()
  const homes = useSavedHomes()
  const missing = favorites.length - homes.length
  return (
    <main className="page saved-page">
      <h1 className="browse-title">{t('nav_saved')}</h1>
      {missing > 0 && <p className="listings-notice">{t('saved_missing', { n: missing })}</p>}
      <div className="listings-grid">
        {homes.map((l, i) => <ListingCard key={l.id} listing={l} index={i} />)}
        {!favorites.length && (
          <div className="listings-empty">
            <p>{t('saved_empty')}</p>
            <Link to="/browse" className="btn btn-primary" style={{ marginTop: 'var(--s4)' }}>{t('nav_home')}</Link>
          </div>
        )}
      </div>
    </main>
  )
}
