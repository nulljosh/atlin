import { Link, NavLink } from 'react-router-dom'
import { useI18n } from '../i18n'
import AtlinMark from './AtlinMark'
import PlaceSearch from './PlaceSearch'
import './Nav.css'

export default function Nav() {
  const { t } = useI18n()
  return (
    <header className="nav">
      <div className="nav-inner">
        <Link to="/" className="nav-logo" aria-label={t('brand')}>
          <AtlinMark size={28} />
          <span>{t('brand')}</span>
        </Link>
        <PlaceSearch />
      </div>
    </header>
  )
}

const tabs = [
  ['/browse', 'nav_home', <path key="i" d="M3 11 12 3l9 8v9a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z" />],
  ['/saved', 'nav_saved', <path key="i" d="M20.84 4.61a5.5 5.5 0 0 0-7.78 0L12 5.67l-1.06-1.06a5.5 5.5 0 0 0-7.78 7.78L12 21.23l8.84-8.84a5.5 5.5 0 0 0 0-7.78z" />],
  ['/settings', 'nav_profile', <g key="i"><circle cx="12" cy="8" r="4" /><path d="M4 21a8 8 0 0 1 16 0z" /></g>]
]

// Home, Saved and Profile across the bottom, the same three as the apps.
export function Tabs() {
  const { t } = useI18n()
  return (
    <nav className="tabs">
      {tabs.map(([to, key, icon]) => (
        <NavLink key={to} to={to} className="tab">
          <svg width="24" height="24" viewBox="0 0 24 24" stroke="currentColor" strokeWidth="1.8" strokeLinejoin="round" aria-hidden="true">{icon}</svg>
          {t(key)}
        </NavLink>
      ))}
    </nav>
  )
}
