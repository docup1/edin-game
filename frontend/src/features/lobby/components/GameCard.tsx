import type { LobbyGame } from '../model';

interface GameCardProps {
  game: LobbyGame;
}

export function GameCard({ game }: GameCardProps) {
  return (
    <article className="grid gap-3 rounded-base border-2 border-border bg-secondary-background p-5 shadow-shadow">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <h2 className="text-xl leading-tight">{game.name}</h2>
        {game.needs_password && (
          <span className="rounded-base border-2 border-border bg-main px-2 py-1 text-sm font-medium text-main-foreground">
            Нужен пароль
          </span>
        )}
      </div>
      <p className="text-sm">
        Занято мест: {game.occupied} из {game.seats}
      </p>
    </article>
  );
}
