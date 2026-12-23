import { useEffect, useRef, useState } from 'react';
import { Link, useNavigate, useParams } from 'react-router';
import { apiClient, ApiError } from '../core/api/httpClient';
import { LoadingIndicator } from '../core/ui/Loading';
import { ProfileGames } from './ProfileGames';
import './player-profile.css';

type Summary = { total: number; wins: number; losses: number; active: number };
type OwnProfile = { name: string; nickname: string; avatar: string | null };
type PublicProfile = { name: string; avatar: string | null; stats: Summary };

function Hero({ nickname, avatar, owner }: { nickname: string; avatar: string | null; owner?: boolean }) {
  const [failed, setFailed] = useState(false);
  useEffect(() => setFailed(false), [avatar]);
  return <section className="citadel-hero">
    <div className="citadel-hero-content">
      <div className="citadel-avatar">{avatar && !failed
        ? <img src={avatar} alt="" onError={() => setFailed(true)} />
        : <span>{Array.from(nickname.trim())[0]?.toLocaleUpperCase() || '✦'}</span>}</div>
      <div className="citadel-identity"><span>Игрок Зитадели</span><h2>{nickname}</h2></div>
      {owner && <Link className="citadel-action" to="/profile/edit">✎ Редактировать</Link>}
    </div>
  </section>;
}
function Stats({ stats }: { stats: Summary }) {
  const rate = stats.total ? Math.round(stats.wins / stats.total * 1000) / 10 : 0;
  return <section className="citadel-stats" aria-label="Игровая статистика">
    {[[stats.total, 'Завершено партий'], [stats.wins, 'Победы'], [stats.losses, 'Поражения'],
      [rate.toLocaleString('ru-RU') + '%', 'Процент побед'], [stats.active, 'Активные']].map(([value, label]) =>
      <div className="citadel-stat" key={label}><strong>{value}</strong><span>{label}</span></div>)}
  </section>;
}
export function OwnProfileContent() {
  const [state, setState] = useState<{ profile: OwnProfile; stats: Summary } | null>(null);
  const [error, setError] = useState('');
  useEffect(() => {
    const controller = new AbortController();
    void Promise.all([
      apiClient.get<OwnProfile>('/api/profile/me', { signal: controller.signal }),
      apiClient.get<{ data: Summary }>('/api/profile/summary', { signal: controller.signal }),
    ]).then(([profile, summary]) => setState({ profile, stats: summary.data }))
      .catch(() => { if (!controller.signal.aborted) setError('Не удалось загрузить профиль.'); });
    return () => controller.abort();
  }, []);
  if (error) return <p role="alert">{error}</p>;
  if (!state) return <LoadingIndicator label="Загружаем профиль…" />;
  return <div className="citadel-profile-content">
    <Hero nickname={state.profile.nickname} avatar={state.profile.avatar} owner />
    <Stats stats={state.stats} />
    <div className="citadel-games"><ProfileGames /></div>
  </div>;
}
export function PublicPlayerPage() {
  const { id = '' } = useParams();
  const [profile, setProfile] = useState<PublicProfile | null>(null);
  const [error, setError] = useState('');
  useEffect(() => {
    const controller = new AbortController();
    setProfile(null); setError('');
    void apiClient.get<{ data: PublicProfile }>('/api/players/' + encodeURIComponent(id) + '/profile', { signal: controller.signal })
      .then(({ data }) => setProfile(data))
      .catch(() => { if (!controller.signal.aborted) setError('Профиль игрока недоступен.'); });
    return () => controller.abort();
  }, [id]);
  return <main className="citadel-profile"><button className="citadel-back" onClick={() => history.back()}>← Назад</button>
    <h1>Профиль игрока</h1>
    {error ? <p role="alert">{error}</p> : profile
      ? <><Hero nickname={profile.name || 'Игрок'} avatar={profile.avatar} /><Stats stats={profile.stats} /></>
      : <LoadingIndicator label="Загружаем профиль…" />}
  </main>;
}
export function ProfileEditPage() {
  const navigate = useNavigate();
  const [original, setOriginal] = useState<OwnProfile | null>(null);
  const [name, setName] = useState('');
  const [nickname, setNickname] = useState('');
  const [image, setImage] = useState<HTMLImageElement | null>(null);
  const [zoom, setZoom] = useState(1);
  const [error, setError] = useState('');
  const [savedLogin, setSavedLogin] = useState('');
  const [busy, setBusy] = useState(false);
  const canvas = useRef<HTMLCanvasElement>(null);
  useEffect(() => {
    const controller = new AbortController();
    void apiClient.get<OwnProfile>('/api/profile/me', { signal: controller.signal })
      .then((p) => { setOriginal(p); setName(p.name); setNickname(p.nickname); })
      .catch(() => { if (!controller.signal.aborted) setError('Не удалось загрузить профиль.'); });
    return () => controller.abort();
  }, []);
  useEffect(() => {
    if (!image || !canvas.current) return;
    const context = canvas.current.getContext('2d');
    if (!context) return;
    const side = Math.min(image.naturalWidth, image.naturalHeight) / zoom;
    context.clearRect(0, 0, 384, 384);
    context.drawImage(image, (image.naturalWidth - side) / 2, (image.naturalHeight - side) / 2, side, side, 0, 0, 384, 384);
  }, [image, zoom]);
  function choose(file?: File) {
    if (!file) return;
    if (!['image/jpeg', 'image/png', 'image/webp'].includes(file.type) || file.size > 8 * 1024 * 1024) {
      setError('Выберите JPEG, PNG или WebP до 8 МБ.'); return;
    }
    const reader = new FileReader();
    reader.onload = () => {
      const picture = new Image();
      picture.onload = () => { setImage(picture); setZoom(1); setError(''); };
      picture.onerror = () => setError('Не удалось прочитать изображение.');
      picture.src = String(reader.result);
    };
    reader.onerror = () => setError('Не удалось прочитать изображение.');
    reader.readAsDataURL(file);
  }
  async function save(event: React.FormEvent) {
    event.preventDefault();
    if (!original || busy) return;
    const nick = nickname.trim().normalize('NFC');
    if (!/^[\p{Script=Cyrillic}\p{Script=Latin}0-9_]{3,24}$/u.test(nick)) {
      setError('Ник должен содержать 3–24 буквы, цифры или подчёркивание.'); return;
    }
    setBusy(true); setError('');
    try {
      if (image && canvas.current) {
        const encoded = canvas.current.toDataURL('image/jpeg', 0.82).split(',')[1];
        await apiClient.request('/api/profile/me/avatar', { method: 'PUT', body: { image: encoded } });
      }
      const changes: Partial<OwnProfile> = {};
      if (name.trim() !== original.name) changes.name = name.trim();
      if (nick !== original.nickname) changes.nickname = nick;
      if (Object.keys(changes).length) {
        const result = await apiClient.request<{ loginChanged: boolean }>('/api/profile/me', { method: 'PATCH', body: changes });
        if (result.loginChanged) { setSavedLogin(nick); return; }
      }
      navigate('/profile');
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : 'Не удалось сохранить профиль.');
    } finally { setBusy(false); }
  }
  return <main className="citadel-profile">
    <Link className="citadel-back" to="/profile">← К профилю</Link><h1>Редактирование профиля</h1>
    {savedLogin ? <section className="citadel-form"><p role="status">Ник изменён на {savedLogin}. Войдите с новым ником.</p>
      <a className="citadel-action" href="/auth/logout">Выйти и войти заново</a></section> :
      original ? <form className="citadel-form" onSubmit={(event) => void save(event)}>
        <label>Имя<input value={name} onChange={(e) => setName(e.target.value)} required maxLength={80} /></label>
        <label>Игровой ник<input value={nickname} onChange={(e) => setNickname(e.target.value)} required maxLength={24} /></label>
        <small>3–24 буквы, цифры или _. Ник используется для входа.</small>
        <label>Фотография<input type="file" accept="image/jpeg,image/png,image/webp" onChange={(e) => choose(e.target.files?.[0])} /></label>
        {image && <><canvas ref={canvas} width="384" height="384" className="citadel-crop" aria-label="Предпросмотр обрезки" />
          <label>Масштаб обрезки<input type="range" min="1" max="3" step="0.05" value={zoom} onChange={(e) => setZoom(Number(e.target.value))} /></label></>}
        {error && <p role="alert">{error}</p>}
        <button className="citadel-action" disabled={busy}>{busy ? 'Сохраняем…' : 'Сохранить'}</button>
      </form> : error ? <p role="alert">{error}</p> : <LoadingIndicator label="Загружаем профиль…" />}
  </main>;
}
