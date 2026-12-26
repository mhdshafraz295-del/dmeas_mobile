import { useTheme } from '../context/ThemeContext';

interface DmeasLogoProps {
  size?: number;
  showText?: boolean;
  subtitle?: string;
}

export function DmeasLogo({
  size = 40,
  showText = true,
  subtitle = 'Admin Portal',
}: DmeasLogoProps) {
  const { resolvedTheme } = useTheme();
  const src =
    resolvedTheme === 'dark'
      ? '/branding/logo_dark.png'
      : '/branding/logo_light.png';

  return (
    <div className="brand-row">
      <img
        src={src}
        alt="DMEAS Shield Emblem"
        width={size}
        height={size}
        style={{ objectFit: 'contain', display: 'block', flexShrink: 0 }}
      />
      {showText && (
        <div>
          <div className="brand-title">DMEAS</div>
          <div className="brand-sub">{subtitle}</div>
        </div>
      )}
    </div>
  );
}
