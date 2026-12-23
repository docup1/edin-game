import { useEffect, useState } from 'react';
import { Link } from 'react-router';
import { apiClient } from './httpClient';

type Profile = { id: number; name: string | null; avatar: string | null; playerId?: string };
export type PlayerProfiles = Map<number, Profile>;

export function usePlayerProfiles(gameId: number | undefined, membersKey: string): PlayerProfiles {
  const [result, setResult] = useState<{ gameId: number; profiles: PlayerProfiles } | null>(null);
  useEffect(() => {
    if (!gameId) return;
    let active = true;
    const refresh = () => {
      void apiClient.get<{ data: Profile[] }>(`/api/games/${gameId}/profiles`)
        .then(({ data }) => {
          if (active && Array.isArray(data)) setResult({ gameId, profiles: new Map(data.map((p) => [p.id, p])) });
        }).catch(() => { /* Keep the last known public profiles while unavailable. */ });
    };
    refresh();
    const timer = window.setInterval(refresh, 45000);
    window.addEventListener('focus', refresh);
    return () => { active = false; window.clearInterval(timer); window.removeEventListener('focus', refresh); };
  }, [gameId, membersKey]);
  return result && result.gameId === gameId ? result.profiles : new Map();
}

export function playerName(id: number, profiles: PlayerProfiles): string {
  const name = profiles.get(id)?.name;
  if (!name) return `Участник ${id}`;
  const duplicate = [...profiles.values()].some((p) => p.id !== id && p.name === name);
  return duplicate ? `${name} · ${id}` : name;
}

export function PlayerAvatar({ id, profiles }: { id: number; profiles: PlayerProfiles }) {
  const name = playerName(id, profiles);
  const avatar = profiles.get(id)?.avatar;
  return <AvatarImage name={name} avatar={avatar} />;
}

export function formatPlayerReferences(text: string, profiles: PlayerProfiles): string {
  return text.replace(/Игрок #\s*(\d+)/g, (_, id: string) => playerName(Number(id), profiles));
}

export function AvatarImage({ name, avatar }: { name: string; avatar?: string | null }) {
  const [failed, setFailed] = useState<string | null>(null);
  const initials = name.split(/\s+/).slice(0, 2).map((part) => Array.from(part)[0] ?? '').join('').toLocaleUpperCase();
  return <span className="player-avatar-image" aria-hidden="true">
    {avatar && failed !== avatar
      ? <img src={avatar} alt="" referrerPolicy="no-referrer" onError={() => setFailed(avatar)} />
      : initials}
  </span>;
}
export function ProfileAvatar({ name, avatar, playerId }: { name: string; avatar?: string | null; playerId?: string }) {
  const image = <AvatarImage name={name} avatar={avatar} />;
  return playerId ? <Link className="profile-link" to={'/players/' + playerId} aria-label={'Профиль игрока ' + name}>
    {image}
  </Link> : image;
}
