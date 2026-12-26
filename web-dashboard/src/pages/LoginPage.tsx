import { AlertCircle, Eye, EyeOff } from 'lucide-react';
import { useState, type FormEvent } from 'react';
import { Navigate, useNavigate } from 'react-router-dom';
import { ApiRequestError } from '../api/client';
import { ThemeSwitcher } from '../components/ThemeSwitcher';
import { useAuth } from '../context/AuthContext';
import { useTheme } from '../context/ThemeContext';
import '../styles/login.css';

/**
 * Subtle, muted institutional radar geometry — no neon glow or incident markers.
 */
function RadarOverlay({ isDark }: { isDark: boolean }) {
  const ringStroke = isDark
    ? 'rgba(6, 214, 240, 0.36)'
    : 'rgba(255, 255, 255, 0.46)';
  const midRingStroke = isDark
    ? 'rgba(6, 214, 240, 0.25)'
    : 'rgba(255, 255, 255, 0.34)';
  const crossStroke = isDark
    ? 'rgba(148, 163, 184, 0.16)'
    : 'rgba(255, 255, 255, 0.22)';
  const sweepStart = isDark
    ? 'rgba(6, 214, 240, 0.28)'
    : 'rgba(6, 214, 240, 0.28)';
  const sweepEdge = isDark
    ? 'rgba(6, 214, 240, 0.62)'
    : 'rgba(255, 255, 255, 0.7)';

  return (
    <svg
      className="cmd-radar-layer"
      viewBox="0 0 600 600"
      preserveAspectRatio="xMidYMid meet"
      aria-hidden="true"
    >
      <defs>
        <linearGradient id="cmdSweepGrad" x1="50%" y1="50%" x2="100%" y2="0%">
          <stop offset="0%" stopColor={sweepStart} />
          <stop offset="100%" stopColor="rgba(6, 214, 240, 0)" />
        </linearGradient>
      </defs>

      <line x1="300" y1="20" x2="300" y2="580" stroke={crossStroke} strokeWidth="1" />
      <line x1="20" y1="300" x2="580" y2="300" stroke={crossStroke} strokeWidth="1" />

      <circle cx="300" cy="300" r="94" fill="none" stroke={ringStroke} strokeWidth="1.2" />
      <circle
        cx="300"
        cy="300"
        r="186"
        fill="none"
        stroke={midRingStroke}
        strokeWidth="1.1"
        strokeDasharray="4 7"
      />
      <circle
        className="cmd-radar-outer"
        cx="300"
        cy="300"
        r="280"
        fill="none"
        stroke={ringStroke}
        strokeWidth="1.35"
      />

      <g className="cmd-radar-sweep">
        <path
          d="M 300 300 L 300 20 A 280 280 0 0 1 497.99 102.01 Z"
          fill="url(#cmdSweepGrad)"
        />
        <line
          x1="300"
          y1="300"
          x2="300"
          y2="20"
          stroke={sweepEdge}
          strokeWidth="1.4"
        />
      </g>
    </svg>
  );
}

export function LoginPage() {
  const { user, login } = useAuth();
  const { resolvedTheme } = useTheme();
  const navigate = useNavigate();

  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [showPassword, setShowPassword] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [submitting, setSubmitting] = useState(false);

  if (user) {
    return <Navigate to="/" replace />;
  }

  const isDark = resolvedTheme === 'dark';
  const canvasLogoSrc = '/branding/logo_dark.png';
  const satelliteSrc = isDark
    ? '/branding/srilanka_satellite_dark.jpg'
    : '/branding/srilanka_satellite_light.jpg';

  const handleSubmit = async (e: FormEvent) => {
    e.preventDefault();
    setError(null);

    if (!email.trim() || !password) {
      setError('Enter your administrator email and password.');
      return;
    }

    setSubmitting(true);
    try {
      await login(email.trim(), password);
      navigate('/', { replace: true });
    } catch (err) {
      if (err instanceof ApiRequestError) {
        setError(err.message);
      } else if (err instanceof Error) {
        setError(err.message);
      } else {
        setError('Unable to sign in.');
      }
    } finally {
      setSubmitting(false);
    }
  };

  return (
    <div className="cmd-login-page">
      {/* Desktop Left Institutional Map Panel */}
      <section className="cmd-visual-pane" aria-label="DMEAS">
        <div className="cmd-map-stage" aria-hidden="true">
          <img src={satelliteSrc} alt="" className="cmd-sat-img" />
          <RadarOverlay isDark={isDark} />
        </div>
        <div className="cmd-visual-scrim" />

        <header className="cmd-visual-header">
          <img
            src={canvasLogoSrc}
            alt="DMEAS Shield Emblem"
            width={32}
            height={32}
            style={{ objectFit: 'contain', display: 'block' }}
          />
          <span className="cmd-brand-wordmark">DMEAS</span>
        </header>

        <div className="cmd-visual-footer">
          <h1 className="cmd-visual-title">
            Disaster Management &amp; Emergency Alert System
          </h1>
          <div className="cmd-coords">7.8731° N · 80.7718° E</div>
        </div>
      </section>

      {/* Mobile Header */}
      <header className="cmd-mobile-hero">
        <div className="cmd-map-stage" aria-hidden="true">
          <img src={satelliteSrc} alt="" className="cmd-sat-img" />
          <RadarOverlay isDark={isDark} />
        </div>
        <div className="cmd-visual-scrim" />

        <div className="cmd-mobile-hero-top">
          <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
            <img
              src={canvasLogoSrc}
              alt="DMEAS Shield Emblem"
              width={28}
              height={28}
              style={{ objectFit: 'contain', display: 'block' }}
            />
            <span className="cmd-brand-wordmark">DMEAS</span>
          </div>
          <ThemeSwitcher />
        </div>

        <div className="cmd-mobile-hero-bottom">
          <h1 className="cmd-mobile-hero-title">
            Disaster Management &amp; Emergency Alert System
          </h1>
          <div className="cmd-coords">7.8731° N · 80.7718° E</div>
        </div>
      </header>

      {/* Right Enterprise Sign-In Surface */}
      <main className="cmd-form-pane">
        <div className="cmd-form-topbar">
          <ThemeSwitcher />
        </div>

        <div className="cmd-form-center">
          <div className="cmd-form-card">
            <form
              className="cmd-form-container"
              onSubmit={handleSubmit}
              noValidate
            >
              <div className="cmd-form-header">
                <h2 className="cmd-form-title">Sign in</h2>
                <p className="cmd-form-subtitle">
                  Enter your credentials to access the DMEAS admin portal.
                </p>
              </div>

              {error && (
                <div className="banner banner-error" role="alert">
                  <AlertCircle size={16} style={{ flexShrink: 0, marginTop: 2 }} />
                  <span>{error}</span>
                </div>
              )}

              <div className="cmd-form-fields">
                <div className="cmd-field">
                  <label htmlFor="admin-email" className="cmd-label">
                    Email address
                  </label>
                  <input
                    id="admin-email"
                    type="email"
                    className="cmd-input"
                    placeholder="name@organization.gov.lk"
                    autoComplete="email"
                    value={email}
                    onChange={(e) => setEmail(e.target.value)}
                    disabled={submitting}
                    required
                  />
                </div>

                <div className="cmd-field">
                  <label htmlFor="admin-password" className="cmd-label">
                    Password
                  </label>
                  <div className="cmd-password-wrap">
                    <input
                      id="admin-password"
                      type={showPassword ? 'text' : 'password'}
                      className="cmd-input cmd-input-password"
                      placeholder="Enter your password"
                      autoComplete="current-password"
                      value={password}
                      onChange={(e) => setPassword(e.target.value)}
                      disabled={submitting}
                      required
                    />
                    <button
                      type="button"
                      className="cmd-visibility-btn"
                      aria-label={showPassword ? 'Hide password' : 'Show password'}
                      onClick={() => setShowPassword((prev) => !prev)}
                    >
                      {showPassword ? <EyeOff size={16} /> : <Eye size={16} />}
                    </button>
                  </div>
                </div>

                <button
                  type="submit"
                  className="cmd-submit-btn"
                  disabled={submitting}
                >
                  {submitting ? 'Signing in...' : 'Sign in'}
                </button>
              </div>

              <p className="cmd-form-note">
                Authorized DMEAS administrators only.
              </p>
            </form>
          </div>
        </div>
      </main>
    </div>
  );
}
