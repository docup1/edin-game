import { useQuietMotion } from '../motion';

type LoadingProps = {
  label?: string;
  variant?: 'section' | 'page' | 'notice';
};

function LoadingArt() {
  const quiet = useQuietMotion();
  return <img
    src={`/art/loading/cards${quiet ? '-still' : ''}.svg`}
    alt=""
    aria-hidden="true"
    className="loading-art"
  />;
}

export function LoadingIndicator({ label = 'Загрузка…', variant = 'section' }: LoadingProps) {
  return (
    <div className={`loading-indicator loading-indicator--${variant}`} role="status">
      <LoadingArt />
      <span>{label}</span>
    </div>
  );
}

export function LoadingMark() {
  return <span className="loading-mark" aria-hidden="true"><LoadingArt /></span>;
}
