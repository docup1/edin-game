import { useEffect, useState } from 'react';
import { Link } from 'react-router';
import { apiClient } from '../core/api/httpClient';
import { LoadingIndicator } from '../core/ui/Loading';
import type {
  ProfileActiveGame,
  ProfileCompletedGame,
  ProfileGamesResponse,
} from '../core/api/types';
import {
  formatProfileGameDate,
  profileGameDate,
  profileGameResultLabel,
  profileGameStatusLabel,
} from './profile-game-policy.mjs';

type LoadState = {
  data: ProfileGamesResponse | null;
  loading: boolean;
  error: string;
};

function ActiveGameCard({ game }: { game: ProfileActiveGame }) {
  const created = formatProfileGameDate(game.created_at);
  return (
    <Link
      className="account-game-card"
      to={game.started ? `/game/${game.id}` : `/lobby/${game.id}`}
    >
      <span className="account-game-card-main">
        <strong>{game.name}</strong>
        <span>
          {profileGameStatusLabel(game)} · {game.occupied}/{game.seats} игроков
        </span>
        {created && <time dateTime={game.created_at ?? undefined}>Создана {created}</time>}
      </span>
              <span className="account-game-card-open">Открыть <Icon name="next" /></span>
    </Link>
  );
}

function CompletedGameCard({ game }: { game: ProfileCompletedGame }) {
  const dateToDisplay = profileGameDate(game);
  const date = formatProfileGameDate(dateToDisplay.value);
  return (
    <Link className="account-game-card" to={`/game/${game.id}`}>
      <span className="account-game-card-main">
        <strong>{game.name}</strong>
        <span>{profileGameResultLabel(game)}</span>
        {date && (
          <time dateTime={dateToDisplay.value ?? undefined}>
            {dateToDisplay.label} {date}
          </time>
        )}
      </span>
              <span className="account-game-card-open">Открыть <Icon name="next" /></span>
    </Link>
  );
}

export function ProfileGames() {
  const [state, setState] = useState<LoadState>({ data: null, loading: true, error: '' });

  useEffect(() => {
    const controller = new AbortController();
    void apiClient
      .get<ProfileGamesResponse>('/api/profile/games', { signal: controller.signal })
      .then((data) => {
        if (!controller.signal.aborted) setState({ data, loading: false, error: '' });
      })
      .catch((cause: unknown) => {
        if (controller.signal.aborted) return;
        setState({
          data: null,
          loading: false,
          error: cause instanceof Error ? cause.message : 'Не удалось загрузить партии.',
        });
      });
    return () => controller.abort();
  }, []);

  if (state.loading) return <LoadingIndicator label="Загружаем ваши партии…" />;
  if (state.error) return <p role="alert">{state.error}</p>;
  if (!state.data) return null;

  return (
    <div className="account-game-sections">
      <section className="neo-panel account-game-section" aria-labelledby="account-active-games">
        <div className="account-game-heading">
          <h2 id="account-active-games">Активные игры</h2>
          <span>{state.data.active.length}</span>
        </div>
        {state.data.active.length ? (
          <div className="account-game-list">
            {state.data.active.map((game) => (
              <ActiveGameCard key={game.id} game={game} />
            ))}
          </div>
        ) : (
          <p className="account-game-empty">Активных игр пока нет.</p>
        )}
      </section>

      <section className="neo-panel account-game-section" aria-labelledby="account-old-games">
        <div className="account-game-heading">
          <h2 id="account-old-games">История игр</h2>
          <span>{state.data.completed.length}</span>
        </div>
        {state.data.completed.length ? (
          <div className="account-game-list">
            {state.data.completed.map((game) => (
              <CompletedGameCard key={game.id} game={game} />
            ))}
          </div>
        ) : (
          <p className="account-game-empty">Завершённых игр пока нет.</p>
        )}
      </section>
    </div>
  );
}
import { Icon } from '../core/ui/Icon';
