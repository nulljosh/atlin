import { lazy, Suspense } from 'react'
import { Routes, Route, Navigate, useLocation } from 'react-router-dom'
import { useAuth } from './context/AuthContext'
import Nav, { Tabs } from './components/Nav'
import Onboarding from './components/Onboarding'
import Footer from './components/Footer'
import Landing from './pages/Landing'
const Listings = lazy(() => import('./pages/Listings'))
const Saved = lazy(() => import('./pages/Saved'))
const ListingDetail = lazy(() => import('./pages/ListingDetail'))
const Login = lazy(() => import('./pages/Login'))
const Register = lazy(() => import('./pages/Register'))
const ForgotPassword = lazy(() => import('./pages/ForgotPassword'))
const Settings = lazy(() => import('./pages/Settings'))
import { WebMCP } from './lib/webmcp'

// The landing runs the real app in a frame-less iframe: /browse?embed. Read once, so it holds as the frame moves between pages.
const embed = new URLSearchParams(window.location.search).has('embed')
document.documentElement.classList.toggle('embed', embed)

export default function App() {
  const { user } = useAuth()
  const { pathname } = useLocation()

  return (
    <div className="app">
      <div className="noise-overlay" />
      {!embed && pathname !== '/' && <><Nav /><Tabs /></>}
      {user && <WebMCP />}
      {!embed && pathname === '/browse' && <Onboarding />}
      <Suspense fallback={<p role="status">Loading…</p>}>
      <Routes>
        <Route path="/login" element={<Login />} />
        <Route path="/register" element={<Register />} />
        <Route path="/forgot-password" element={<ForgotPassword />} />
        <Route path="/" element={user ? <Navigate to="/browse" replace /> : <Landing />} />
        <Route path="/browse" element={<Listings />} />
        <Route path="/saved" element={<Saved />} />
        <Route path="/listing/:id" element={<ListingDetail />} />
        <Route path="/settings" element={<Settings />} />
      </Routes>
      </Suspense>
      <Footer />
    </div>
  )
}
